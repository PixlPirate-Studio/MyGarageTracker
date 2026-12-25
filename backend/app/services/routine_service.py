"""GarageTracker routine checks, run by the scheduler.

- Arrival rules, once a day each at their time: "Sam isn't at School yet" or
  "Sam isn't Home (curfew 10:00 PM)".
- Severe weather: warnings from the US National Weather Service (free, no
  key) for where each family member is. Each warning is sent once per person.
- Gone quiet: someone's phone that usually checks in hasn't for a long while
  (dead battery, phone off, app removed). Sent once per quiet spell.
"""

from __future__ import annotations

import logging
from datetime import UTC, datetime, timedelta

import httpx
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.garagetracker import (
    ArrivalRule,
    PersonPlaceEvent,
    PersonPoint,
    PersonPresence,
    Place,
    SafetyEvent,
    WeatherNotice,
)
from app.models.user import User
from app.services.driver_profile_service import shown_name
from app.services.post_commit import after_commit
from app.services.settings_service import SettingsService
from app.utils.datetime_utils import utc_now
from app.utils.household_time import household_zone

logger = logging.getLogger(__name__)

#: A rule is checked in this window after its time; later (say the server was
#: off) it's skipped for the day rather than sending a stale alert.
CHECK_WINDOW_MIN = 60
#: Only people seen this recently get weather warnings.
WEATHER_RECENT = timedelta(hours=3)
#: A phone silent this long, after checking in on each of the last few days.
QUIET_AFTER = timedelta(hours=6)
QUIET_HISTORY_DAYS = 3
#: Warnings worth waking someone for.
WEATHER_SEVERITIES = {"Extreme", "Severe"}
NWS_URL = "https://api.weather.gov/alerts/active"
NWS_HEADERS = {
    "User-Agent": "GarageTracker (self-hosted family locator)",
    "Accept": "application/geo+json",
}


def clock(minute: int) -> str:
    hour, mins = divmod(minute, 60)
    suffix = "AM" if hour < 12 else "PM"
    return f"{(hour % 12) or 12}:{mins:02d} {suffix}"


def _dispatch_later(
    db: AsyncSession, event_type: str, messages: list[tuple[str, str]], label: str
) -> None:
    async def _send(own: AsyncSession) -> None:
        from app.services.notifications.dispatcher import NotificationDispatcher

        dispatcher = NotificationDispatcher(own)
        for title, body in messages:
            await dispatcher.dispatch(event_type=event_type, title=title, message=body)

    after_commit(db, _send, label=label)


async def check_arrival_rules(db: AsyncSession, now: datetime | None = None) -> int:
    """Check rules whose time has just come. Returns how many alerts were sent."""
    now_utc = (now or utc_now()).replace(tzinfo=None)
    zone = household_zone()
    local = now_utc.replace(tzinfo=UTC).astimezone(zone)
    today = local.date().isoformat()
    minute = local.hour * 60 + local.minute
    midnight_utc = (
        local.replace(hour=0, minute=0, second=0, microsecond=0)
        .astimezone(UTC)
        .replace(tzinfo=None)
    )
    rules = (await db.scalars(select(ArrivalRule).where(ArrivalRule.enabled.is_(True)))).all()
    if not rules:
        return 0
    from app.services.privacy_service import sharing_states

    states = await sharing_states(db, {r.user_id for r in rules})
    messages: list[tuple[str, str]] = []
    for rule in rules:
        if rule.last_checked == today or len(rule.days) != 7 or rule.days[local.weekday()] != "1":
            continue
        if not rule.minute <= minute < rule.minute + CHECK_WINDOW_MIN:
            continue
        rule.last_checked = today
        place = await db.get(Place, rule.place_id)
        user = await db.get(User, rule.user_id)
        if place is None or user is None:
            continue
        inside = await db.scalar(
            select(PersonPresence.inside).where(
                PersonPresence.user_id == rule.user_id, PersonPresence.place_id == rule.place_id
            )
        )
        ok = bool(inside)
        if not ok and rule.kind == "arrive_by":
            arrived = await db.scalar(
                select(PersonPlaceEvent.id)
                .where(
                    PersonPlaceEvent.user_id == rule.user_id,
                    PersonPlaceEvent.place_id == rule.place_id,
                    PersonPlaceEvent.kind == "arrived",
                    PersonPlaceEvent.at >= midnight_utc,
                )
                .limit(1)
            )
            ok = arrived is not None
        if ok:
            continue
        name = await shown_name(db, user)
        note = ""
        state = states.get(rule.user_id)
        if state is not None and state.paused:
            note = " Their location is paused."
        elif state is not None and state.approximate:
            note = " They're sharing their area only, so this may be wrong."
        else:
            last = await db.scalar(
                select(PersonPoint.timestamp)
                .where(PersonPoint.user_id == rule.user_id)
                .order_by(PersonPoint.timestamp.desc())
                .limit(1)
            )
            if last is None or now_utc - last > timedelta(hours=2):
                note = " Their phone hasn't reported in a while, so this may be wrong."
        if rule.kind == "be_at":
            title = f"{name} isn't at {place.name}"
            body = f"{name} wasn't at {place.name} at {clock(rule.minute)} (curfew).{note}"
        else:
            title = f"{name} hasn't arrived at {place.name}"
            body = f"{name} wasn't at {place.name} by {clock(rule.minute)}.{note}"
        messages.append((title, body))
    if messages:
        _dispatch_later(db, "arrival_alert", messages, "arrival alerts")
    await db.commit()
    return len(messages)


async def _nws_alerts(client: httpx.AsyncClient, lat: float, lon: float) -> list[dict]:
    try:
        response = await client.get(
            NWS_URL, params={"point": f"{lat:.3f},{lon:.3f}", "status": "actual"}, timeout=15
        )
    except httpx.HTTPError as exc:
        logger.info("Weather check failed: %s", exc)
        return []
    if response.status_code != 200:
        # Outside the US (400/404) or the service is down: nothing to say.
        return []
    try:
        features = response.json().get("features", [])
    except ValueError:
        return []
    return [f.get("properties", {}) for f in features if isinstance(f, dict)]


async def check_weather(db: AsyncSession, client: httpx.AsyncClient | None = None) -> int:
    """Send new severe weather warnings for where people are. Returns how many."""
    if not await SettingsService.get_bool(db, "notify_weather_alerts", True):
        return 0
    from app.services.person_tracking_service import PersonTrackingService
    from app.services.privacy_service import sharing_states

    people = PersonTrackingService(db)
    active_ids = set((await db.scalars(select(User.id).where(User.is_active.is_(True)))).all())
    sharing = await people.sharing_user_ids(active_ids)
    paused = {uid for uid, s in (await sharing_states(db, sharing)).items() if s.paused}
    latest = await people.latest_points(sharing - paused)
    cutoff = utc_now().replace(tzinfo=None) - WEATHER_RECENT
    spots: dict[tuple[float, float], list[int]] = {}
    for uid, point in latest.items():
        if point.timestamp >= cutoff:
            spots.setdefault((round(point.latitude, 2), round(point.longitude, 2)), []).append(uid)
    if not spots:
        return 0
    own_client = client is None
    client = client or httpx.AsyncClient(headers=NWS_HEADERS)
    messages: list[tuple[str, str]] = []
    try:
        for (lat, lon), uids in spots.items():
            for alert in await _nws_alerts(client, lat, lon):
                if alert.get("severity") not in WEATHER_SEVERITIES:
                    continue
                if alert.get("messageType") not in ("Alert", "Update"):
                    continue
                alert_id = str(alert.get("id") or "")[:200]
                event = alert.get("event") or "Weather warning"
                if not alert_id:
                    continue
                for uid in uids:
                    if await db.get(WeatherNotice, (alert_id, uid)) is not None:
                        continue
                    db.add(WeatherNotice(alert_id=alert_id, user_id=uid))
                    user = await db.get(User, uid)
                    name = await shown_name(db, user) if user else "Someone"
                    headline = alert.get("headline") or alert.get("areaDesc") or ""
                    messages.append((f"{event} where {name} is", headline[:300]))
                    # For the app's notification feed (each phone picks who it hears about).
                    db.add(
                        SafetyEvent(
                            user_id=uid, kind="weather", message=f"{event}: {headline}"[:300]
                        )
                    )
    finally:
        if own_client:
            await client.aclose()
    if messages:
        _dispatch_later(db, "weather_alert", messages, "weather alerts")
    # Forget notices after two weeks; warnings don't last that long.
    old = utc_now().replace(tzinfo=None) - timedelta(days=14)
    for row in (await db.scalars(select(WeatherNotice).where(WeatherNotice.sent_at < old))).all():
        await db.delete(row)
    await db.commit()
    return len(messages)


async def check_inactivity(db: AsyncSession, now: datetime | None = None) -> int:
    """ "Sam's phone has been quiet for 7 hours": once per quiet spell."""
    if not await SettingsService.get_bool(db, "notify_inactivity", True):
        return 0
    from app.services.person_tracking_service import PersonTrackingService
    from app.services.privacy_service import sharing_states

    now_utc = (now or utc_now()).replace(tzinfo=None)
    people = PersonTrackingService(db)
    active_ids = set((await db.scalars(select(User.id).where(User.is_active.is_(True)))).all())
    sharing = await people.sharing_user_ids(active_ids)
    # Someone who paused sharing chose to be quiet.
    paused = {uid for uid, s in (await sharing_states(db, sharing)).items() if s.paused}
    latest = await people.latest_points(sharing - paused)
    messages: list[tuple[str, str]] = []
    for uid, point in latest.items():
        quiet = now_utc - point.timestamp
        if quiet < QUIET_AFTER or quiet > timedelta(days=QUIET_HISTORY_DAYS):
            continue
        # Only for phones that normally check in every day.
        usual = True
        for days_back in range(1, QUIET_HISTORY_DAYS + 1):
            day_end = point.timestamp - timedelta(days=days_back - 1)
            day_start = day_end - timedelta(days=1)
            seen = await db.scalar(
                select(PersonPoint.id)
                .where(
                    PersonPoint.user_id == uid,
                    PersonPoint.timestamp >= day_start,
                    PersonPoint.timestamp < day_end,
                )
                .limit(1)
            )
            if seen is None:
                usual = False
                break
        if not usual:
            continue
        notice_id = f"quiet:{uid}:{point.timestamp.isoformat()}"[:200]
        if await db.get(WeatherNotice, (notice_id, uid)) is not None:
            continue
        db.add(WeatherNotice(alert_id=notice_id, user_id=uid))
        user = await db.get(User, uid)
        name = await shown_name(db, user) if user else "Someone"
        hours = int(quiet.total_seconds() // 3600)
        battery = point.battery_pct
        why = (
            f" Their battery was at {int(battery)}%, so it may have died."
            if battery is not None and battery <= 15
            else ""
        )
        messages.append(
            (
                f"{name}'s phone has gone quiet",
                f"{name}'s phone hasn't checked in for {hours} hours.{why}",
            )
        )
        db.add(
            SafetyEvent(
                user_id=uid, kind="quiet", message=f"No check-in for {hours} hours.{why}"[:300]
            )
        )
    if messages:
        _dispatch_later(db, "inactivity_alert", messages, "inactivity alerts")
    await db.commit()
    return len(messages)


async def send_pet_routines(db: AsyncSession, now: datetime | None = None) -> int:
    """ "Time for Max's morning walk": each pet routine once a day at its time."""
    from app.models.garagetracker import Pet, PetRoutine

    now_utc = (now or utc_now()).replace(tzinfo=None)
    local = now_utc.replace(tzinfo=UTC).astimezone(household_zone())
    today = local.date().isoformat()
    minute = local.hour * 60 + local.minute
    messages: list[tuple[str, str]] = []
    rows = (
        await db.execute(
            select(PetRoutine, Pet)
            .join(Pet, Pet.id == PetRoutine.pet_id)
            .where(PetRoutine.enabled.is_(True))
        )
    ).all()
    for routine, pet in rows:
        if routine.last_sent == today or routine.days[local.weekday()] != "1":
            continue
        if not routine.minute <= minute < routine.minute + CHECK_WINDOW_MIN:
            continue
        routine.last_sent = today
        note = f" {routine.notes}" if routine.notes else ""
        messages.append(
            (
                f"{pet.name}: {routine.title}",
                f"Time for {pet.name}'s {routine.title.lower()}.{note}",
            )
        )
    if messages:
        _dispatch_later(db, "pet_routine", messages, "pet routines")
    await db.commit()
    return len(messages)
