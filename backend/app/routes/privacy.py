"""GarageTracker privacy and routine alerts.

- /api/privacy/me: pause sharing, or share only your area, for a while.
- /api/privacy/views: who looked at your location.
- /api/privacy/links: guest links that show your location until they expire;
  /api/share/{token} is what a guest's browser reads (no sign-in).
- /api/arrival-rules: "Alert if Sam isn't at School by 8:00 on weekdays" and
  curfews ("...isn't Home at 10 PM").
"""

from __future__ import annotations

from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import ArrivalRule, Place, ShareLink, UserMapProfile
from app.models.user import User
from app.services.auth import acts_as_admin, require_auth
from app.services.driver_profile_service import DriverProfileService
from app.services.privacy_service import (
    FOREVER,
    family_setting,
    find_share_link,
    new_share_link,
    round_area,
    sharing_state,
    views_of,
)
from app.services.safety_service import visible_user_ids
from app.utils.datetime_utils import utc_now

router = APIRouter(tags=["Privacy"])


def _signed_in(user: User | None) -> User:
    if user is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "Turn on sign-in so each person has their own account."
        )
    return user


# MARK: - Pause and area only


class PrivacyState(BaseModel):
    paused: bool = False
    #: When sharing comes back on by itself; null while paused means until
    #: turned back on.
    paused_until: datetime | None = None
    approximate: bool = False
    approx_until: datetime | None = None
    #: What the family admin allows.
    can_pause: bool = True
    can_share_area: bool = True
    guest_links: bool = True
    view_log: bool = True


class PrivacyChange(BaseModel):
    #: "pause" or "area".
    what: str = Field(pattern="^(pause|area)$")
    #: How long, in minutes; 0 to turn it off now; -1 until turned back on.
    minutes: int = Field(ge=-1, le=60 * 24 * 30)


async def _state(db: AsyncSession, user_id: int) -> PrivacyState:
    current = await sharing_state(db, user_id)
    return PrivacyState(
        paused=current.paused,
        paused_until=(
            current.paused_until
            if current.paused_until is not None and current.paused_until < FOREVER
            else None
        ),
        approximate=current.approximate,
        approx_until=(
            current.approx_until
            if current.approx_until is not None and current.approx_until < FOREVER
            else None
        ),
        can_pause=await family_setting(db, "privacy_allow_pause"),
        can_share_area=await family_setting(db, "privacy_allow_area"),
        guest_links=await family_setting(db, "privacy_guest_links"),
        view_log=await family_setting(db, "privacy_view_log"),
    )


@router.get("/api/privacy/me", response_model=PrivacyState)
async def my_privacy(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> PrivacyState:
    return await _state(db, _signed_in(current_user).id)


@router.post("/api/privacy/me", response_model=PrivacyState)
async def change_privacy(
    payload: PrivacyChange,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PrivacyState:
    """Pause sharing, or share only your area, for a while (or stop doing so)."""
    user = _signed_in(current_user)
    key = "privacy_allow_pause" if payload.what == "pause" else "privacy_allow_area"
    if payload.minutes != 0 and not await family_setting(db, key):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, "Your family's settings don't allow this right now."
        )
    profile = await db.get(UserMapProfile, user.id)
    if profile is None:
        profile = UserMapProfile(user_id=user.id)
        db.add(profile)
    if payload.minutes == 0:
        until = None
    elif payload.minutes < 0:
        until = FOREVER
    else:
        until = utc_now().replace(tzinfo=None) + timedelta(minutes=payload.minutes)
    if payload.what == "pause":
        profile.paused_until = until
    else:
        profile.approx_until = until
    await db.commit()
    return await _state(db, user.id)


# MARK: - Who looked


class LocationViewOut(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None
    last_at: datetime
    times: int


@router.get("/api/privacy/views", response_model=list[LocationViewOut])
async def who_looked(
    days: int = 7,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[LocationViewOut]:
    """Who looked at your location, newest first."""
    user = _signed_in(current_user)
    since = utc_now().replace(tzinfo=None) - timedelta(days=max(1, min(days, 30)))
    rows = await views_of(db, user.id, since)
    infos = await DriverProfileService(db).driver_infos({uid for uid, _, _ in rows})
    return [
        LocationViewOut(
            user_id=uid,
            name=infos[uid].name,
            avatar_url=infos[uid].avatar_url,
            last_at=at,
            times=n,
        )
        for uid, at, n in rows
        if uid in infos
    ]


# MARK: - Guest links


class ShareLinkIn(BaseModel):
    hours: float = Field(gt=0, le=72)
    label: str = Field(default="", max_length=60)


class ShareLinkOut(BaseModel):
    id: int
    label: str
    created_at: datetime
    expires_at: datetime
    #: Only when it's made: the page to send, relative to the server.
    path: str | None = None


def _link_out(link: ShareLink, token: str | None = None) -> ShareLinkOut:
    return ShareLinkOut(
        id=link.id,
        label=link.label,
        created_at=link.created_at,
        expires_at=link.expires_at,
        path=f"/share/{token}" if token else None,
    )


@router.get("/api/privacy/links", response_model=list[ShareLinkOut])
async def my_links(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[ShareLinkOut]:
    user = _signed_in(current_user)
    now = utc_now().replace(tzinfo=None)
    rows = await db.scalars(
        select(ShareLink)
        .where(ShareLink.user_id == user.id, ShareLink.expires_at > now)
        .order_by(ShareLink.created_at.desc())
    )
    return [_link_out(link) for link in rows.all()]


@router.post("/api/privacy/links", response_model=ShareLinkOut, status_code=201)
async def make_link(
    payload: ShareLinkIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ShareLinkOut:
    """A link anyone can open to see where you are, until it expires."""
    user = _signed_in(current_user)
    if not await family_setting(db, "privacy_guest_links"):
        raise HTTPException(
            status.HTTP_403_FORBIDDEN, "Guest links are turned off for your family."
        )
    link, token = await new_share_link(db, user.id, payload.hours, payload.label)
    await db.commit()
    return _link_out(link, token)


@router.delete("/api/privacy/links/{link_id}", status_code=204)
async def stop_link(
    link_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    user = _signed_in(current_user)
    link = await db.get(ShareLink, link_id)
    if link is None or link.user_id != user.id:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Link not found")
    await db.delete(link)
    await db.commit()


class SharedLocation(BaseModel):
    name: str
    avatar_url: str | None = None
    latitude: float | None = None
    longitude: float | None = None
    timestamp: datetime | None = None
    speed_kmh: float | None = None
    battery_pct: float | None = None
    paused: bool = False
    approximate: bool = False
    expires_at: datetime


@router.get("/api/share/{token}", response_model=SharedLocation)
async def shared_location(token: str, db: AsyncSession = Depends(get_db)) -> SharedLocation:
    """What a guest link shows. No sign-in: the link itself is the key."""
    link = await find_share_link(db, token) if len(token) <= 64 else None
    if link is None or not await family_setting(db, "privacy_guest_links"):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "This link has expired.")
    from app.services.person_tracking_service import PersonTrackingService

    people = PersonTrackingService(db)
    info = (await DriverProfileService(db).driver_infos({link.user_id})).get(link.user_id)
    name = info.name if info else "Someone"
    state = await sharing_state(db, link.user_id)
    sharing = await people.sharing_user_ids({link.user_id})
    point = (await people.latest_points(sharing)).get(link.user_id) if sharing else None
    if point is None or state.paused:
        return SharedLocation(name=name, paused=state.paused, expires_at=link.expires_at)
    rough = state.approximate
    return SharedLocation(
        name=name,
        # The photo needs a sign-in to load, so a guest gets initials instead.
        latitude=round_area(point.latitude) if rough else point.latitude,
        longitude=round_area(point.longitude) if rough else point.longitude,
        timestamp=point.timestamp,
        speed_kmh=None if rough else point.speed_kmh,
        battery_pct=point.battery_pct,
        approximate=rough,
        expires_at=link.expires_at,
    )


# MARK: - Arrival rules


class ArrivalRuleIn(BaseModel):
    user_id: int
    place_id: int
    #: "arrive_by": alert if they haven't got there by the time.
    #: "be_at": a curfew, alert if they aren't there at the time.
    kind: str = Field(default="arrive_by", pattern="^(arrive_by|be_at)$")
    #: Monday first, e.g. "1111100" for weekdays.
    days: str = Field(default="1111100", pattern=r"^[01]{7}$")
    #: Minutes after midnight.
    minute: int = Field(ge=0, le=1439)
    enabled: bool = True


class ArrivalRuleOut(BaseModel):
    id: int
    user_id: int
    place_id: int
    kind: str
    days: str
    minute: int
    enabled: bool
    person_name: str
    place_name: str


async def _rule_out(db: AsyncSession, rule: ArrivalRule) -> ArrivalRuleOut:
    info = (await DriverProfileService(db).driver_infos({rule.user_id})).get(rule.user_id)
    place = await db.get(Place, rule.place_id)
    return ArrivalRuleOut(
        id=rule.id,
        user_id=rule.user_id,
        place_id=rule.place_id,
        kind=rule.kind,
        days=rule.days,
        minute=rule.minute,
        enabled=rule.enabled,
        person_name=info.name if info else "Someone",
        place_name=place.name if place else "a place",
    )


async def _check_rule(db: AsyncSession, user: User, payload: ArrivalRuleIn) -> None:
    if payload.user_id != user.id and not acts_as_admin(user):
        if payload.user_id not in await visible_user_ids(db, user):
            raise HTTPException(status.HTTP_403_FORBIDDEN, "You can't see this person.")
    if await db.get(Place, payload.place_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Place not found")
    if await db.get(User, payload.user_id) is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Person not found")


@router.get("/api/arrival-rules", response_model=list[ArrivalRuleOut])
async def list_rules(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[ArrivalRuleOut]:
    user = _signed_in(current_user)
    visible = set(await visible_user_ids(db, user)) | {user.id}
    rules = (await db.scalars(select(ArrivalRule).order_by(ArrivalRule.minute))).all()
    return [await _rule_out(db, r) for r in rules if acts_as_admin(user) or r.user_id in visible]


@router.post("/api/arrival-rules", response_model=ArrivalRuleOut, status_code=201)
async def make_rule(
    payload: ArrivalRuleIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ArrivalRuleOut:
    user = _signed_in(current_user)
    await _check_rule(db, user, payload)
    rule = ArrivalRule(**payload.model_dump(), created_by=user.id)
    db.add(rule)
    await db.commit()
    await db.refresh(rule)
    return await _rule_out(db, rule)


@router.put("/api/arrival-rules/{rule_id}", response_model=ArrivalRuleOut)
async def change_rule(
    rule_id: int,
    payload: ArrivalRuleIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ArrivalRuleOut:
    user = _signed_in(current_user)
    rule = await db.get(ArrivalRule, rule_id)
    if rule is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")
    await _check_rule(db, user, payload)
    for key, value in payload.model_dump().items():
        setattr(rule, key, value)
    # A changed time may be later today, so let it run again.
    rule.last_checked = None
    await db.commit()
    return await _rule_out(db, rule)


@router.delete("/api/arrival-rules/{rule_id}", status_code=204)
async def delete_rule(
    rule_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    user = _signed_in(current_user)
    rule = await db.get(ArrivalRule, rule_id)
    if rule is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Alert not found")
    if rule.user_id not in (
        set(await visible_user_ids(db, user)) | {user.id}
    ) and not acts_as_admin(user):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "You can't change this alert.")
    await db.delete(rule)
    await db.commit()
