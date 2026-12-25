"""Safety, driving reports and circles (GarageTracker), the Life360-style parts.

* ``POST /api/safety/sos``             I need help (or the app detected a crash)
* ``POST /api/safety/events/{id}/ok``  I'm OK (ends an SOS or crash alert)
* ``GET  /api/safety/events``          recent alerts for the people I can see
* ``POST /api/driving/trips``          a drive's safety numbers, from the phone app
* ``GET  /api/driving/report``         a person's driving report (last N days)
* ``/api/circles``                     groups of people who see each other
"""

from __future__ import annotations

from datetime import UTC, date, datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import delete, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import Circle, CircleMember, DriveSummary, SafetyEvent
from app.models.user import User
from app.services.auth import acts_as_admin, require_auth
from app.services.driver_profile_service import DriverProfileService, shown_name
from app.services.safety_service import SafetyService, visible_user_ids
from app.utils.datetime_utils import utc_now

router = APIRouter(tags=["Safety and circles"])


def _signed_in(user: User | None) -> User:
    if user is None:
        raise HTTPException(
            status_code=409,
            detail="Turn on sign-in (Settings, System, Authentication Mode) to use safety features.",
        )
    return user


def _now() -> datetime:
    return utc_now().replace(tzinfo=None)


# MARK: - Safety


class SosIn(BaseModel):
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    #: "sos" when someone pressed the button; "crash" when the app detected one.
    kind: str = Field(default="sos", pattern="^(sos|crash)$")
    message: str = Field(default="", max_length=300)


class SafetyEventOut(BaseModel):
    id: int
    user_id: int
    name: str
    avatar_url: str | None = None
    kind: str
    latitude: float | None = None
    longitude: float | None = None
    message: str
    created_at: datetime
    resolved_at: datetime | None = None


async def _events_out(db: AsyncSession, rows: list[SafetyEvent]) -> list[SafetyEventOut]:
    infos = await DriverProfileService(db).driver_infos({r.user_id for r in rows})
    out = []
    for r in rows:
        info = infos.get(r.user_id)
        out.append(
            SafetyEventOut(
                id=r.id,
                user_id=r.user_id,
                name=info.name if info else "Someone",
                avatar_url=info.avatar_url if info else None,
                kind=r.kind,
                latitude=r.latitude,
                longitude=r.longitude,
                message=r.message,
                created_at=r.created_at,
                resolved_at=r.resolved_at,
            )
        )
    return out


@router.post("/api/safety/sos", response_model=SafetyEventOut)
async def send_sos(
    payload: SosIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SafetyEventOut:
    user = _signed_in(current_user)
    event = await SafetyService(db).record(
        user.id,
        payload.kind,
        latitude=payload.latitude,
        longitude=payload.longitude,
        message=payload.message,
    )
    await db.commit()
    assert event is not None
    return (await _events_out(db, [event]))[0]


class RingIn(BaseModel):
    user_id: int


@router.post("/api/safety/ring", response_model=SafetyEventOut)
async def ring_phone(
    payload: RingIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SafetyEventOut:
    """Ring someone's phone: their GarageTracker app plays a loud alert, and the
    family's alert service sends it too."""
    user = _signed_in(current_user)
    if payload.user_id == user.id or payload.user_id not in await visible_user_ids(db, user):
        raise HTTPException(status_code=404, detail="Person not found")
    target = await db.get(User, payload.user_id)
    target_name = await shown_name(db, target) if target else "someone"
    event = await SafetyService(db).record(
        user.id, "ring", message=f"@{payload.user_id} {target_name}"
    )
    await db.commit()
    assert event is not None
    return (await _events_out(db, [event]))[0]


@router.post("/api/safety/events/{event_id}/ok", response_model=SafetyEventOut)
async def im_ok(
    event_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SafetyEventOut:
    """End your own SOS or crash alert, and tell everyone you're OK."""
    user = _signed_in(current_user)
    event = await db.get(SafetyEvent, event_id)
    if event is None or event.user_id != user.id:
        raise HTTPException(status_code=404, detail="Alert not found")
    if event.resolved_at is None:
        event.resolved_at = _now()
        if event.kind in ("sos", "crash"):
            await SafetyService(db).record(user.id, "checkin", message="I'm OK.")
            from app.services.home_webhook import notify_home

            notify_home(
                db,
                {
                    "event": "safe",
                    "active": False,
                    "user_id": user.id,
                    "name": user.full_name or user.username,
                },
            )
    await db.commit()
    return (await _events_out(db, [event]))[0]


@router.get("/api/safety/events", response_model=list[SafetyEventOut])
async def recent_events(
    hours: int = Query(24, ge=1, le=24 * 30),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[SafetyEventOut]:
    people = await visible_user_ids(db, current_user)
    rows = (
        await db.scalars(
            select(SafetyEvent)
            .where(
                SafetyEvent.user_id.in_(people),
                SafetyEvent.created_at >= _now() - timedelta(hours=hours),
            )
            .order_by(SafetyEvent.created_at.desc())
            .limit(200)
        )
    ).all()
    from app.services.safety_service import hide_private_alerts

    shown = await hide_private_alerts(db, current_user.id if current_user else None, list(rows))
    return await _events_out(db, shown)


# MARK: - Who gets mine

ALERT_CATEGORIES = ("places", "low_battery", "drives", "flights", "quiet", "weather", "safety")


class SosContactsOut(BaseModel):
    #: Family members who get your SOS and crash alerts; empty means everyone.
    user_ids: list[int] = Field(default_factory=list)


class AlertRecipientsOut(BaseModel):
    #: category -> the people who get your alerts of that kind. A missing or
    #: empty category means everyone you share with gets it.
    picks: dict[str, list[int]] = Field(default_factory=dict)


async def _picks(db: AsyncSession, user_id: int) -> dict[str, list[int]]:
    from app.models.garagetracker import AlertRecipient

    rows = (await db.scalars(select(AlertRecipient).where(AlertRecipient.user_id == user_id))).all()
    out: dict[str, list[int]] = {}
    for r in rows:
        out.setdefault(r.category, []).append(r.contact_user_id)
    return {k: sorted(v) for k, v in out.items()}


async def _set_pick(db: AsyncSession, user_id: int, category: str, ids: list[int]) -> None:
    from sqlalchemy import delete

    from app.models.garagetracker import AlertRecipient

    if category not in ALERT_CATEGORIES:
        raise HTTPException(400, f"Unknown alert type: {category}")
    await db.execute(
        delete(AlertRecipient).where(
            AlertRecipient.user_id == user_id, AlertRecipient.category == category
        )
    )
    for uid in sorted(set(ids) - {user_id}):
        if await db.get(User, uid) is not None:
            db.add(AlertRecipient(user_id=user_id, category=category, contact_user_id=uid))


@router.get("/api/alerts/recipients", response_model=AlertRecipientsOut)
async def get_alert_recipients(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> AlertRecipientsOut:
    user = _signed_in(current_user)
    return AlertRecipientsOut(picks=await _picks(db, user.id))


@router.put("/api/alerts/recipients", response_model=AlertRecipientsOut)
async def set_alert_recipients(
    payload: AlertRecipientsOut,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> AlertRecipientsOut:
    """Set who gets each kind of your alerts. Only the categories sent change."""
    user = _signed_in(current_user)
    for category, ids in payload.picks.items():
        await _set_pick(db, user.id, category, ids)
    await db.commit()
    return AlertRecipientsOut(picks=await _picks(db, user.id))


@router.get("/api/safety/sos-contacts", response_model=SosContactsOut)
async def get_sos_contacts(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SosContactsOut:
    user = _signed_in(current_user)
    return SosContactsOut(user_ids=(await _picks(db, user.id)).get("safety", []))


@router.put("/api/safety/sos-contacts", response_model=SosContactsOut)
async def set_sos_contacts(
    payload: SosContactsOut,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SosContactsOut:
    user = _signed_in(current_user)
    await _set_pick(db, user.id, "safety", payload.user_ids)
    await db.commit()
    return await get_sos_contacts(db, current_user)


# MARK: - Driving


class DriveIn(BaseModel):
    client_id: str = Field(min_length=1, max_length=40)
    vin: str | None = Field(default=None, max_length=17)
    started_at: datetime
    ended_at: datetime
    distance_km: float = Field(ge=0, le=5000)
    max_speed_kmh: float = Field(default=0, ge=0, le=400)
    hard_brakes: int = Field(default=0, ge=0, le=10000)
    rapid_accels: int = Field(default=0, ge=0, le=10000)
    speeding_seconds: int = Field(default=0, ge=0, le=86400)
    phone_seconds: int = Field(default=0, ge=0, le=86400)
    score: int = Field(default=100, ge=0, le=100)


class DriveOut(BaseModel):
    id: int
    started_at: datetime
    ended_at: datetime
    distance_km: float
    max_speed_kmh: float
    hard_brakes: int
    rapid_accels: int
    speeding_seconds: int
    phone_seconds: int
    score: int


class DrivingReport(BaseModel):
    user_id: int
    name: str
    days: int
    drives: int
    distance_km: float
    max_speed_kmh: float
    hard_brakes: int
    rapid_accels: int
    speeding_seconds: int
    phone_seconds: int
    #: Distance-weighted average of the drives' scores; null with no drives.
    score: int | None
    recent: list[DriveOut]


@router.post("/api/driving/trips", response_model=DriveOut)
async def save_drive(
    payload: DriveIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriveOut:
    user = _signed_in(current_user)
    row = await db.scalar(
        select(DriveSummary).where(
            DriveSummary.user_id == user.id, DriveSummary.client_id == payload.client_id
        )
    )
    is_new = row is None
    if row is None:
        row = DriveSummary(user_id=user.id, client_id=payload.client_id)
        db.add(row)
    from datetime import UTC

    def utc(value: datetime) -> datetime:
        return value.astimezone(UTC).replace(tzinfo=None) if value.tzinfo else value

    row.vin = payload.vin
    row.started_at = utc(payload.started_at)
    row.ended_at = utc(payload.ended_at)
    row.distance_km = payload.distance_km
    row.max_speed_kmh = payload.max_speed_kmh
    row.hard_brakes = payload.hard_brakes
    row.rapid_accels = payload.rapid_accels
    row.speeding_seconds = payload.speeding_seconds
    row.phone_seconds = payload.phone_seconds
    row.score = payload.score
    if is_new and payload.distance_km >= 1:
        _drive_alert(db, await shown_name(db, user), payload.distance_km, payload.score)
    await db.commit()
    await db.refresh(row)
    return DriveOut.model_validate(row, from_attributes=True)


def _drive_alert(db: AsyncSession, name: str, distance_km: float, score: int) -> None:
    """ "Jared finished a drive: 14.7 mi, score 92" (if the family turned it on)."""
    from app.services.post_commit import after_commit

    miles = distance_km / 1.609344

    async def _send(own: AsyncSession) -> None:
        from app.services.notifications.dispatcher import NotificationDispatcher

        await NotificationDispatcher(own).dispatch(
            event_type="drive_completed",
            title=f"{name} finished a drive",
            message=f"{name} drove {miles:.1f} mi ({distance_km:.1f} km). Score {score}.",
        )

    after_commit(db, _send, label="drive completed")


class FamilyDriver(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None
    drives: int
    distance_km: float
    max_speed_kmh: float
    hard_brakes: int
    rapid_accels: int
    speeding_seconds: int
    phone_seconds: int
    score: int | None


class FamilyWeek(BaseModel):
    #: Monday of the week (household calendar).
    week_start: date
    drives: int
    distance_km: float
    hard_brakes: int
    rapid_accels: int
    speeding_seconds: int
    phone_seconds: int
    #: Who drove fastest this week, and how fast.
    top_speed_kmh: float
    top_speed_user_id: int | None
    people: list[FamilyDriver]


@router.get("/api/driving/family", response_model=FamilyWeek)
async def family_week(
    weeks_ago: int = Query(0, ge=0, le=52),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> FamilyWeek:
    """Everyone's driving for one week (Monday to Sunday), for the weekly report."""
    from app.services.safety_service import full_sharing_with
    from app.utils.household_time import household_zone

    me = _signed_in(current_user)
    zone = household_zone()
    today = datetime.now(UTC).astimezone(zone).date()
    monday = today - timedelta(days=today.weekday()) - timedelta(weeks=weeks_ago)
    start = (
        datetime.combine(monday, datetime.min.time(), tzinfo=zone)
        .astimezone(UTC)
        .replace(tzinfo=None)
    )
    end = start + timedelta(days=7)
    people = [
        uid
        for uid in sorted(await visible_user_ids(db, me))
        if await full_sharing_with(db, me, uid)
    ]
    rows = list(
        (
            await db.scalars(
                select(DriveSummary).where(
                    DriveSummary.user_id.in_(people),
                    DriveSummary.started_at >= start,
                    DriveSummary.started_at < end,
                )
            )
        ).all()
    )
    infos = await DriverProfileService(db).driver_infos(set(people))
    out: list[FamilyDriver] = []
    for uid in people:
        mine = [r for r in rows if r.user_id == uid]
        weight = sum(max(r.distance_km, 0.1) for r in mine)
        out.append(
            FamilyDriver(
                user_id=uid,
                name=infos[uid].name if uid in infos else "",
                avatar_url=infos[uid].avatar_url if uid in infos else None,
                drives=len(mine),
                distance_km=round(sum(r.distance_km for r in mine), 1),
                max_speed_kmh=max((r.max_speed_kmh for r in mine), default=0),
                hard_brakes=sum(r.hard_brakes for r in mine),
                rapid_accels=sum(r.rapid_accels for r in mine),
                speeding_seconds=sum(r.speeding_seconds for r in mine),
                phone_seconds=sum(r.phone_seconds for r in mine),
                score=round(sum(r.score * max(r.distance_km, 0.1) for r in mine) / weight)
                if mine
                else None,
            )
        )
    out.sort(key=lambda d: (-d.drives, d.name.lower()))
    fastest = max(out, key=lambda d: d.max_speed_kmh, default=None)
    return FamilyWeek(
        week_start=monday,
        drives=sum(d.drives for d in out),
        distance_km=round(sum(d.distance_km for d in out), 1),
        hard_brakes=sum(d.hard_brakes for d in out),
        rapid_accels=sum(d.rapid_accels for d in out),
        speeding_seconds=sum(d.speeding_seconds for d in out),
        phone_seconds=sum(d.phone_seconds for d in out),
        top_speed_kmh=fastest.max_speed_kmh if fastest else 0,
        top_speed_user_id=fastest.user_id if fastest and fastest.max_speed_kmh > 0 else None,
        people=out,
    )


@router.get("/api/driving/report", response_model=DrivingReport)
async def driving_report(
    user_id: int | None = Query(None),
    days: int = Query(7, ge=1, le=365),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DrivingReport:
    me = _signed_in(current_user)
    who = user_id or me.id
    if who not in await visible_user_ids(db, current_user):
        raise HTTPException(status_code=404, detail="Person not found")
    from app.services.safety_service import full_sharing_with

    if not await full_sharing_with(db, current_user, who):
        raise HTTPException(status_code=403, detail="Driving reports aren't shared in your group")
    rows = list(
        (
            await db.scalars(
                select(DriveSummary)
                .where(
                    DriveSummary.user_id == who,
                    DriveSummary.started_at >= _now() - timedelta(days=days),
                )
                .order_by(DriveSummary.started_at.desc())
            )
        ).all()
    )
    distance = sum(r.distance_km for r in rows)
    score = (
        round(
            sum(r.score * max(r.distance_km, 0.1) for r in rows)
            / sum(max(r.distance_km, 0.1) for r in rows)
        )
        if rows
        else None
    )
    infos = await DriverProfileService(db).driver_infos({who})
    return DrivingReport(
        user_id=who,
        name=infos[who].name if who in infos else "",
        days=days,
        drives=len(rows),
        distance_km=round(distance, 1),
        max_speed_kmh=max((r.max_speed_kmh for r in rows), default=0),
        hard_brakes=sum(r.hard_brakes for r in rows),
        rapid_accels=sum(r.rapid_accels for r in rows),
        speeding_seconds=sum(r.speeding_seconds for r in rows),
        phone_seconds=sum(r.phone_seconds for r in rows),
        score=score,
        recent=[DriveOut.model_validate(r, from_attributes=True) for r in rows[:20]],
    )


# MARK: - Circles


class CircleIn(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    #: "full" or "light". Left out = unchanged (new groups: full).
    sharing: str | None = Field(default=None, pattern="^(full|light)$")
    #: When a temporary group ends; null for never. Left out = unchanged.
    ends_at: datetime | None = None


class CircleMemberIn(BaseModel):
    user_id: int


class CircleMemberOut(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None


class CircleOut(BaseModel):
    id: int
    name: str
    members: list[CircleMemberOut]
    sharing: str = "full"
    ends_at: datetime | None = None


def _naive(value: datetime | None) -> datetime | None:
    """Stored times are naive UTC."""
    if value is None:
        return None
    if value.tzinfo is not None:
        value = value.astimezone(UTC).replace(tzinfo=None)
    return value


async def _circles_out(db: AsyncSession, circles: list[Circle]) -> list[CircleOut]:
    if not circles:
        return []
    links = (
        await db.execute(
            select(CircleMember.circle_id, CircleMember.user_id).where(
                CircleMember.circle_id.in_([c.id for c in circles])
            )
        )
    ).all()
    infos = await DriverProfileService(db).driver_infos({u for _, u in links})
    by_circle: dict[int, list[CircleMemberOut]] = {c.id: [] for c in circles}
    for circle_id, uid in links:
        info = infos.get(uid)
        if info:
            by_circle[circle_id].append(
                CircleMemberOut(user_id=uid, name=info.name, avatar_url=info.avatar_url)
            )
    return [
        CircleOut(
            id=c.id,
            name=c.name,
            members=sorted(by_circle[c.id], key=lambda m: m.name.lower()),
            sharing=c.sharing or "full",
            ends_at=c.ends_at,
        )
        for c in circles
    ]


async def _my_circle(db: AsyncSession, user: User, circle_id: int) -> Circle:
    circle = await db.get(Circle, circle_id)
    member = await db.get(CircleMember, (circle_id, user.id))
    if circle is None or (member is None and not acts_as_admin(user)):
        raise HTTPException(status_code=404, detail="Circle not found")
    return circle


@router.get("/api/circles", response_model=list[CircleOut])
async def my_circles(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[CircleOut]:
    user = _signed_in(current_user)
    now = utc_now().replace(tzinfo=None)
    # Temporary groups disappear once they end.
    query = (
        select(Circle)
        .where((Circle.ends_at.is_(None)) | (Circle.ends_at > now))
        .order_by(Circle.name)
    )
    if not acts_as_admin(user):
        query = query.join(CircleMember, CircleMember.circle_id == Circle.id).where(
            CircleMember.user_id == user.id
        )
    return await _circles_out(db, list((await db.scalars(query)).all()))


@router.post("/api/circles", response_model=CircleOut)
async def create_circle(
    payload: CircleIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> CircleOut:
    user = _signed_in(current_user)
    circle = Circle(
        name=payload.name.strip(),
        created_by=user.id,
        sharing=payload.sharing or "full",
        ends_at=_naive(payload.ends_at),
    )
    db.add(circle)
    await db.flush()
    db.add(CircleMember(circle_id=circle.id, user_id=user.id))
    await db.commit()
    return (await _circles_out(db, [circle]))[0]


@router.put("/api/circles/{circle_id}", response_model=CircleOut)
async def rename_circle(
    circle_id: int,
    payload: CircleIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> CircleOut:
    circle = await _my_circle(db, _signed_in(current_user), circle_id)
    circle.name = payload.name.strip()
    if payload.sharing is not None:
        circle.sharing = payload.sharing
    if "ends_at" in payload.model_fields_set:
        circle.ends_at = _naive(payload.ends_at)
    await db.commit()
    return (await _circles_out(db, [circle]))[0]


@router.post("/api/circles/{circle_id}/members", response_model=CircleOut)
async def add_member(
    circle_id: int,
    payload: CircleMemberIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> CircleOut:
    circle = await _my_circle(db, _signed_in(current_user), circle_id)
    person = await db.get(User, payload.user_id)
    if person is None or not person.is_active:
        raise HTTPException(status_code=404, detail="Person not found")
    if await db.get(CircleMember, (circle_id, person.id)) is None:
        db.add(CircleMember(circle_id=circle_id, user_id=person.id))
    await db.commit()
    return (await _circles_out(db, [circle]))[0]


@router.delete("/api/circles/{circle_id}/members/{user_id}", response_model=CircleOut)
async def remove_member(
    circle_id: int,
    user_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> CircleOut:
    """Take someone out of a circle (or leave it yourself)."""
    circle = await _my_circle(db, _signed_in(current_user), circle_id)
    await db.execute(
        delete(CircleMember).where(
            CircleMember.circle_id == circle_id, CircleMember.user_id == user_id
        )
    )
    await db.commit()
    return (await _circles_out(db, [circle]))[0]


@router.delete("/api/circles/{circle_id}", status_code=204)
async def delete_circle(
    circle_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    circle = await _my_circle(db, _signed_in(current_user), circle_id)
    await db.delete(circle)
    await db.commit()


# MARK: - Alert settings


#: On/off family settings, with their defaults (besides the speed alert).
FAMILY_SWITCHES = {
    "notify_safety_alerts": True,
    "notify_low_battery": True,
    "notify_place_alerts": True,
    "notify_arrival_alerts": True,
    "notify_weather_alerts": True,
    "notify_drive_completed": False,
    "notify_flights": True,
    "notify_pet_routines": True,
    "notify_inactivity": True,
    "privacy_allow_pause": True,
    "privacy_allow_area": True,
    "privacy_view_log": True,
    "privacy_guest_links": True,
}


class SafetySettings(BaseModel):
    #: Alert when someone drives faster than this; 0 for off.
    speed_alert_kmh: float = 0
    notify_safety_alerts: bool = True
    notify_low_battery: bool = True
    notify_place_alerts: bool = True
    notify_arrival_alerts: bool = True
    notify_weather_alerts: bool = True
    notify_drive_completed: bool = False
    notify_flights: bool = True
    notify_pet_routines: bool = True
    notify_inactivity: bool = True
    privacy_allow_pause: bool = True
    privacy_allow_area: bool = True
    privacy_view_log: bool = True
    privacy_guest_links: bool = True


class SafetySettingsIn(BaseModel):
    speed_alert_kmh: float = Field(ge=0, le=300)
    notify_safety_alerts: bool
    notify_low_battery: bool
    #: The rest are optional: left out means unchanged.
    notify_place_alerts: bool | None = None
    notify_arrival_alerts: bool | None = None
    notify_weather_alerts: bool | None = None
    notify_drive_completed: bool | None = None
    notify_flights: bool | None = None
    notify_pet_routines: bool | None = None
    notify_inactivity: bool | None = None
    privacy_allow_pause: bool | None = None
    privacy_allow_area: bool | None = None
    privacy_view_log: bool | None = None
    privacy_guest_links: bool | None = None


async def _read_settings(db: AsyncSession) -> SafetySettings:
    from app.services.settings_service import SettingsService

    raw = await SettingsService.get(db, "speed_alert_kmh")
    try:
        speed = float(raw.value) if raw is not None and raw.value else 0.0
    except ValueError:
        speed = 0.0
    switches = {
        key: await SettingsService.get_bool(db, key, default)
        for key, default in FAMILY_SWITCHES.items()
    }
    return SafetySettings(speed_alert_kmh=speed, **switches)


@router.get("/api/safety/settings", response_model=SafetySettings)
async def get_safety_settings(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> SafetySettings:
    return await _read_settings(db)


@router.put("/api/safety/settings", response_model=SafetySettings)
async def set_safety_settings(
    payload: SafetySettingsIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SafetySettings:
    """Server-wide alert settings (admins, when sign-in is on)."""
    from app.services.settings_service import SettingsService

    if not acts_as_admin(current_user):
        raise HTTPException(status_code=403, detail="Only an admin can change alert settings")
    values = {"speed_alert_kmh": str(round(payload.speed_alert_kmh, 1))}
    for key in FAMILY_SWITCHES:
        value = getattr(payload, key)
        if value is not None:
            values[key] = "true" if value else "false"
    for key, value in values.items():
        await SettingsService.set(db, key, value)
    await db.commit()
    return await _read_settings(db)
