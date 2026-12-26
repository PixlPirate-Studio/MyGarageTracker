"""The GarageTracker phone app: signing in, pairing by QR code, sessions.

How the app stays signed in:

1. It signs in once, with a username and password (``POST /api/app/login``)
   or by scanning a QR code from the website (``POST /api/app/pair``).
2. Either way it gets a long-lived *device key*. Only its SHA-256 is stored.
3. Whenever it needs to talk to the server it trades the key for a normal
   short session (``POST /api/app/session``): the same bearer token and CSRF
   token the website uses, so every other API works unchanged.

Each phone shows up on the website (My driver profile) and can be signed out
from there. None of this needs a cookie, so these paths skip the CSRF check.
"""

from __future__ import annotations

import hashlib
import re
import secrets
from datetime import timedelta

from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.models.garagetracker import AppDevice, AppPairCode, Circle, CircleMember
from app.models.settings import Setting
from app.models.user import User

# Shares the sign-in rate limit with the website's login.
from app.routes.auth import limiter
from app.services.auth import (
    acts_as_admin,
    authenticate_user,
    create_access_token,
    get_auth_mode,
    hash_password,
    require_auth,
)
from app.services.driver_profile_service import DriverProfileService
from app.services.hashed_tokens import issue_csrf_token
from app.services.safety_service import visible_user_ids
from app.services.settings_service import parse_bool
from app.utils.datetime_utils import utc_now
from app.utils.unit_resolution import new_user_unit_kwargs

router = APIRouter(prefix="/api/app", tags=["Phone app"])

#: Bumped when the app and server stop understanding each other.
APP_API_VERSION = 1
DEVICE_KEY_PREFIX = "gtapp_"
PAIR_CODE_TTL = timedelta(minutes=10)
#: An invite sent to someone else can take longer to get to.
INVITE_TTL = timedelta(days=2)
#: Easy to type if the camera won't scan: no 0/O or 1/I/L.
_PAIR_ALPHABET = "ABCDEFGHJKMNPQRSTUVWXYZ23456789"


def _digest(value: str) -> str:
    # A 256-bit random key or a one-time code that expires in minutes, not a password.
    return hashlib.sha256(value.encode()).hexdigest()


class AppInfo(BaseModel):
    app: str
    api_version: int
    server_version: str
    #: "none", "local" or "oidc". The app needs sign-in turned on.
    auth_mode: str
    sign_in_ready: bool


class AppLogin(BaseModel):
    username: str = Field(min_length=1, max_length=100)
    password: str = Field(min_length=1, max_length=200)
    device_name: str = Field(default="iPhone", max_length=80)


class AppPair(BaseModel):
    code: str = Field(min_length=4, max_length=32)
    device_name: str = Field(default="iPhone", max_length=80)


class AppSessionRequest(BaseModel):
    device_key: str = Field(min_length=10, max_length=200)


class AppSession(BaseModel):
    access_token: str
    csrf_token: str
    expires_in: int
    user_id: int
    username: str


class AppSignedIn(BaseModel):
    device_id: int
    #: Keep this safe (the iPhone keychain). It is never shown again.
    device_key: str
    session: AppSession


class PairCode(BaseModel):
    code: str
    expires_in: int


class AppDeviceOut(BaseModel):
    id: int
    name: str
    created_at: str
    last_used_at: str | None


@router.get("/info", response_model=AppInfo)
async def app_info(db: AsyncSession = Depends(get_db)) -> AppInfo:
    """What the app checks first: is this a GarageTracker server it can use?"""
    mode = await get_auth_mode(db)
    users = await db.scalar(select(func.count()).select_from(User)) or 0
    return AppInfo(
        app="GarageTracker",
        api_version=APP_API_VERSION,
        server_version=settings.app_version,
        auth_mode=mode,
        sign_in_ready=mode != "none" and users > 0,
    )


async def _new_session(db: AsyncSession, user: User) -> AppSession:
    minutes = settings.access_token_expire_minutes
    token = create_access_token(
        data={"sub": str(user.id), "username": user.username},
        expires_delta=timedelta(minutes=minutes),
    )
    csrf = await issue_csrf_token(db, user.id)
    return AppSession(
        access_token=token,
        csrf_token=csrf,
        expires_in=minutes * 60,
        user_id=user.id,
        username=user.username,
    )


async def _sign_in(db: AsyncSession, user: User, device_name: str) -> AppSignedIn:
    if not user.is_active:
        raise HTTPException(status.HTTP_403_FORBIDDEN, "This account is turned off.")
    key = DEVICE_KEY_PREFIX + secrets.token_urlsafe(32)
    device = AppDevice(
        user_id=user.id,
        name=" ".join(device_name.split())[:80] or "iPhone",
        key_hash=_digest(key),
        last_used_at=utc_now(),
    )
    db.add(device)
    user.last_login = utc_now()
    session = await _new_session(db, user)
    await db.commit()
    await db.refresh(device)
    return AppSignedIn(device_id=device.id, device_key=key, session=session)


async def _require_sign_in_mode(db: AsyncSession) -> None:
    if await get_auth_mode(db) == "none":
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Sign-in is turned off on this server. Turn it on in Settings, System, "
            "Authentication Mode, then try again.",
        )


@router.post("/login", response_model=AppSignedIn)
@limiter.limit(settings.rate_limit_auth)
async def app_login(
    request: Request, payload: AppLogin, db: AsyncSession = Depends(get_db)
) -> AppSignedIn:
    """Sign the app in with a username and password."""
    await _require_sign_in_mode(db)
    user = await authenticate_user(db, payload.username, payload.password)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "Wrong username or password.")
    return await _sign_in(db, user, payload.device_name)


@router.post("/pair", response_model=AppSignedIn)
@limiter.limit(settings.rate_limit_auth)
async def app_pair(
    request: Request, payload: AppPair, db: AsyncSession = Depends(get_db)
) -> AppSignedIn:
    """Sign the app in with the one-time code from the website's QR code."""
    await _require_sign_in_mode(db)
    code = payload.code.strip().upper().replace("-", "").replace(" ", "")
    row = await db.get(AppPairCode, _digest(code))
    if row is None or row.expires_at <= utc_now():
        raise HTTPException(
            status.HTTP_401_UNAUTHORIZED,
            "That code has expired. Make a new QR code on the website.",
        )
    user = await db.get(User, row.user_id)
    await db.delete(row)
    if user is None:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "That account no longer exists.")
    return await _sign_in(db, user, payload.device_name)


@router.post("/session", response_model=AppSession)
async def app_session(payload: AppSessionRequest, db: AsyncSession = Depends(get_db)) -> AppSession:
    """Trade the device key for a fresh session."""
    device = await db.scalar(
        select(AppDevice).where(AppDevice.key_hash == _digest(payload.device_key))
    )
    if device is None:
        raise HTTPException(
            status.HTTP_401_UNAUTHORIZED, "This phone was signed out. Sign in again."
        )
    user = await db.get(User, device.user_id)
    if user is None or not user.is_active:
        raise HTTPException(status.HTTP_401_UNAUTHORIZED, "This account can't sign in.")
    device.last_used_at = utc_now()
    session = await _new_session(db, user)
    await db.commit()
    return session


def _signed_in(user: User | None) -> User:
    if user is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT,
            "Turn on sign-in (Settings, System, Authentication Mode) to use the phone app.",
        )
    return user


@router.post("/codes", response_model=PairCode)
async def make_pair_code(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> PairCode:
    """A one-time code for the website to show as a QR code (10 minutes)."""
    user = _signed_in(current_user)
    await db.execute(
        delete(AppPairCode).where(
            (AppPairCode.user_id == user.id) | (AppPairCode.expires_at <= utc_now())
        )
    )
    code = "".join(secrets.choice(_PAIR_ALPHABET) for _ in range(8))
    db.add(
        AppPairCode(code_hash=_digest(code), user_id=user.id, expires_at=utc_now() + PAIR_CODE_TTL)
    )
    await db.commit()
    return PairCode(code=code, expires_in=int(PAIR_CODE_TTL.total_seconds()))


@router.get("/devices", response_model=list[AppDeviceOut])
async def my_devices(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[AppDeviceOut]:
    """Phones signed in to this account."""
    user = _signed_in(current_user)
    rows = (
        await db.scalars(
            select(AppDevice).where(AppDevice.user_id == user.id).order_by(AppDevice.created_at)
        )
    ).all()
    return [
        AppDeviceOut(
            id=d.id,
            name=d.name,
            created_at=d.created_at.isoformat(),
            last_used_at=d.last_used_at.isoformat() if d.last_used_at else None,
        )
        for d in rows
    ]


@router.delete("/devices/{device_id}", status_code=status.HTTP_204_NO_CONTENT)
async def sign_out_device(
    device_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    """Sign a phone out. It has to sign in again to come back."""
    user = _signed_in(current_user)
    device = await db.get(AppDevice, device_id)
    if device is None or device.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Phone not found")
    await db.delete(device)
    await db.commit()


# --- family: members and invites ---------------------------------------------


class FamilyMember(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None
    is_admin: bool = False
    is_you: bool = False
    #: Sharing their location from a phone or tracker.
    share_location: bool = True
    #: Phones signed in with the GarageTracker app.
    phones: int = 0
    #: "Mom", "Partner", "Friend"... or None.
    role: str | None = None


class InviteIn(BaseModel):
    #: Invite someone new by name, or give user_id to make a fresh code for
    #: someone who already has an account.
    name: str | None = Field(default=None, min_length=1, max_length=80)
    user_id: int | None = None
    #: Put them straight into this group (and only this one, if they're new).
    circle_id: int | None = None
    #: Who they are to the family: mom, dad, child, grandparent, partner,
    #: friend or other. Optional.
    role: str | None = Field(
        default=None, pattern="^(mom|dad|child|grandparent|partner|friend|other)$"
    )


#: The app's role choices, stored in the account's relationship fields.
ROLES: dict[str, tuple[str, str | None]] = {
    "mom": ("parent", "Mom"),
    "dad": ("parent", "Dad"),
    "child": ("child", None),
    "grandparent": ("grandparent", None),
    "partner": ("spouse", None),
    "friend": ("friend", None),
    "other": ("other", None),
}
ROLE_LABELS = {
    "spouse": "Partner",
    "child": "Child",
    "parent": "Parent",
    "sibling": "Sibling",
    "grandparent": "Grandparent",
    "grandchild": "Grandchild",
    "in_law": "In-law",
    "friend": "Friend",
}


def role_label(user: User) -> str | None:
    if user.relationship_custom:
        return user.relationship_custom
    return ROLE_LABELS.get(user.relationship or "")


class Invite(BaseModel):
    user_id: int
    name: str
    code: str
    expires_in: int


@router.get("/members", response_model=list[FamilyMember])
async def family_members(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[FamilyMember]:
    """Everyone in the family: all active accounts for an admin, else the people you can see."""
    user = _signed_in(current_user)
    if acts_as_admin(user):
        ids = set((await db.scalars(select(User.id).where(User.is_active.is_(True)))).all())
    else:
        ids = set(await visible_user_ids(db, user))
    ids.add(user.id)
    infos = await DriverProfileService(db).driver_infos(ids)
    people = {u.id: u for u in (await db.scalars(select(User).where(User.id.in_(ids)))).all()}
    admins = {uid for uid, u in people.items() if acts_as_admin(u)}
    phone_rows = await db.execute(
        select(AppDevice.user_id, func.count())
        .where(AppDevice.user_id.in_(ids))
        .group_by(AppDevice.user_id)
    )
    phones = {uid: n for uid, n in phone_rows.all()}
    members = [
        FamilyMember(
            user_id=info.user_id,
            name=info.name,
            avatar_url=info.avatar_url,
            is_admin=info.user_id in admins,
            is_you=info.user_id == user.id,
            share_location=info.share_location,
            phones=phones.get(info.user_id, 0),
            role=role_label(people[info.user_id]) if info.user_id in people else None,
        )
        for info in infos.values()
    ]
    members.sort(key=lambda m: (not m.is_you, m.name.lower()))
    return members


def _username_base(name: str) -> str:
    base = re.sub(r"[^a-z0-9]+", "", name.lower())[:20]
    return base if len(base) >= 3 else f"{base}family"[:20]


@router.post("/invite", response_model=Invite)
async def invite(
    payload: InviteIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> Invite:
    """Invite a family member (admin). Makes their account if needed and a
    one-time code their phone scans to join, so they never need a password."""
    user = _signed_in(current_user)
    if not acts_as_admin(user):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only a family admin can invite people.")

    if payload.user_id is not None:
        member = await db.get(User, payload.user_id)
        if member is None or not member.is_active:
            raise HTTPException(status.HTTP_404_NOT_FOUND, "That person wasn't found.")
        if payload.role:
            member.relationship, member.relationship_custom = ROLES[payload.role]
    elif payload.name:
        name = payload.name.strip()
        if not name:
            raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Enter their name.")
        # Inviting someone means the family has more than one person.
        setting = await db.scalar(select(Setting).where(Setting.key == "multi_user_enabled"))
        if setting is None:
            db.add(Setting(key="multi_user_enabled", value="true"))
        elif not parse_bool(setting.value, default=False):
            setting.value = "true"
        base = _username_base(name)
        username, n = base, 1
        while await db.scalar(select(User.id).where(User.username == username)) is not None:
            n += 1
            username = f"{base}{n}"
        unit_kwargs = await new_user_unit_kwargs(db)
        role = ROLES.get(payload.role or "", (None, None))
        member = User(
            username=username,
            email=f"{username}@family.example.com",
            full_name=name,
            # Nobody types this: the phone joins with the code below. An admin
            # can set a real password on the website later if wanted.
            hashed_password=hash_password(secrets.token_urlsafe(32)),
            is_active=True,
            is_admin=False,
            relationship=role[0],
            relationship_custom=role[1],
            show_on_family_dashboard=True,
            **unit_kwargs,
        )
        db.add(member)
        await db.flush()
    else:
        raise HTTPException(status.HTTP_422_UNPROCESSABLE_ENTITY, "Enter their name.")

    if payload.circle_id is not None and await db.get(Circle, payload.circle_id) is not None:
        exists = await db.get(CircleMember, (payload.circle_id, member.id))
        if exists is None:
            db.add(CircleMember(circle_id=payload.circle_id, user_id=member.id))

    await db.execute(
        delete(AppPairCode).where(
            (AppPairCode.user_id == member.id) | (AppPairCode.expires_at <= utc_now())
        )
    )
    code = "".join(secrets.choice(_PAIR_ALPHABET) for _ in range(8))
    db.add(
        AppPairCode(code_hash=_digest(code), user_id=member.id, expires_at=utc_now() + INVITE_TTL)
    )
    await db.commit()
    return Invite(
        user_id=member.id,
        name=member.full_name or member.username,
        code=code,
        expires_in=int(INVITE_TTL.total_seconds()),
    )


@router.delete("/members/{user_id}", status_code=status.HTTP_204_NO_CONTENT)
async def remove_member(
    user_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    """Take someone out of the family completely (admin).

    Their phones are signed out, they leave every group, and their account is
    switched off so they can't sign back in. Their old records stay with the
    family's history; nobody sees their location anymore.
    """
    from app.models.garagetracker import AlertRecipient, CircleMember

    user = _signed_in(current_user)
    if not acts_as_admin(user):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Only a family admin can remove people.")
    if user_id == user.id:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "You can't remove yourself.")
    member = await db.get(User, user_id)
    if member is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "That person wasn't found.")
    await db.execute(delete(AppDevice).where(AppDevice.user_id == user_id))
    await db.execute(delete(AppPairCode).where(AppPairCode.user_id == user_id))
    await db.execute(delete(CircleMember).where(CircleMember.user_id == user_id))
    await db.execute(
        delete(AlertRecipient).where(
            (AlertRecipient.user_id == user_id) | (AlertRecipient.contact_user_id == user_id)
        )
    )
    member.is_active = False
    await db.commit()
