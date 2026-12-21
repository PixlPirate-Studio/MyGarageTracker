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
import secrets
from datetime import timedelta

from fastapi import APIRouter, Depends, HTTPException, Request, status
from pydantic import BaseModel, Field
from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.config import settings
from app.database import get_db
from app.models.garagetracker import AppDevice, AppPairCode
from app.models.user import User

# Shares the sign-in rate limit with the website's login.
from app.routes.auth import limiter
from app.services.auth import (
    authenticate_user,
    create_access_token,
    get_auth_mode,
    require_auth,
)
from app.services.hashed_tokens import issue_csrf_token
from app.utils.datetime_utils import utc_now

router = APIRouter(prefix="/api/app", tags=["Phone app"])

#: Bumped when the app and server stop understanding each other.
APP_API_VERSION = 1
DEVICE_KEY_PREFIX = "gtapp_"
PAIR_CODE_TTL = timedelta(minutes=10)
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
