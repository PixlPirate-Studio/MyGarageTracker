"""Safety (GarageTracker): circles, SOS, crash alerts, "I'm safe", low-battery and
speeding alerts, like Life360.

Alerts go out through the server's notification services (ntfy, Pushover,
Gotify...) so every phone subscribed gets them, and they're listed in the app
and on the website for the people who can see that person.
"""

from __future__ import annotations

import logging
from datetime import datetime, timedelta

from sqlalchemy import exists, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.garagetracker import Circle, CircleMember, SafetyEvent
from app.models.user import User
from app.services.driver_profile_service import shown_name
from app.services.post_commit import after_commit
from app.services.settings_service import SettingsService
from app.utils.datetime_utils import utc_now

logger = logging.getLogger(__name__)

LOW_BATTERY_PCT = 15.0
#: Don't repeat the same alert for a person sooner than this.
REPEAT_AFTER = {
    "low_battery": timedelta(hours=6),
    "speeding": timedelta(minutes=15),
}


def _live_group():
    """Groups that still count: not temporary, or not ended yet."""
    now = utc_now().replace(tzinfo=None)
    return (Circle.ends_at.is_(None)) | (Circle.ends_at > now)


async def circle_ids(db: AsyncSession, user_id: int) -> set[int]:
    return set(
        (
            await db.execute(
                select(CircleMember.circle_id)
                .join(Circle, Circle.id == CircleMember.circle_id)
                .where(CircleMember.user_id == user_id, _live_group())
            )
        ).scalars()
    )


async def full_sharing_with(db: AsyncSession, viewer: User | None, target_id: int) -> bool:
    """May viewer see target's history and driving reports? Yes with no groups,
    for yourself, or when you share a "full sharing" group; a "light sharing"
    group shows live location only."""
    if viewer is None or viewer.id == target_id:
        return True
    if not await db.scalar(select(exists().where(Circle.id.is_not(None), _live_group()))):
        return True
    mine = await circle_ids(db, viewer.id)
    if not mine:
        return False
    shared = await db.scalar(
        select(
            exists().where(
                CircleMember.user_id == target_id,
                CircleMember.circle_id.in_(mine),
                CircleMember.circle_id.in_(select(Circle.id).where(Circle.sharing == "full")),
            )
        )
    )
    return bool(shared)


async def visible_user_ids(db: AsyncSession, current_user: User | None) -> set[int]:
    """Whose location (and safety alerts) the current person may see.

    Everyone sharing their location, narrowed to the people in your circles once
    any circle exists. You always see yourself.
    """
    from app.services.person_tracking_service import PersonTrackingService

    active = set((await db.execute(select(User.id).where(User.is_active.is_(True)))).scalars())
    visible = await PersonTrackingService(db).sharing_user_ids(active)
    if current_user is not None:
        any_circles = await db.scalar(select(exists().where(Circle.id.is_not(None), _live_group())))
        if any_circles:
            mine = await circle_ids(db, current_user.id)
            members = (
                set(
                    (
                        await db.execute(
                            select(CircleMember.user_id).where(CircleMember.circle_id.in_(mine))
                        )
                    ).scalars()
                )
                if mine
                else set()
            )
            visible &= members
        visible.add(current_user.id)
    return visible


class SafetyService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def record(
        self,
        user_id: int,
        kind: str,
        *,
        latitude: float | None = None,
        longitude: float | None = None,
        message: str = "",
        at: datetime | None = None,
    ) -> SafetyEvent | None:
        """Store an event and send the alert after the commit.

        Low battery and speeding aren't repeated within their quiet period.
        """
        now = at or utc_now().replace(tzinfo=None)
        quiet = REPEAT_AFTER.get(kind)
        if quiet is not None:
            recent = await self.db.scalar(
                select(
                    exists().where(
                        SafetyEvent.user_id == user_id,
                        SafetyEvent.kind == kind,
                        SafetyEvent.created_at > now - quiet,
                    )
                )
            )
            if recent:
                return None
        event = SafetyEvent(
            user_id=user_id,
            kind=kind,
            latitude=latitude,
            longitude=longitude,
            message=message[:300],
            created_at=now,
        )
        self.db.add(event)
        await self.db.flush()

        user = await self.db.get(User, user_id)
        name = await shown_name(self.db, user) if user else "Someone"
        title, body = self._words(kind, name, message, latitude, longitude)
        setting = "notify_low_battery" if kind == "low_battery" else "notify_safety_alerts"

        async def _send(own: AsyncSession) -> None:
            if not await SettingsService.get_bool(own, setting, default=True):
                return
            from app.services.notifications.dispatcher import NotificationDispatcher

            await NotificationDispatcher(own).dispatch(
                event_type="low_battery" if kind == "low_battery" else "safety_alert",
                title=title,
                message=body,
            )

        after_commit(self.db, _send, label=f"{kind} alert for user {user_id}")
        if kind in ("sos", "crash"):
            from app.services.home_webhook import notify_home

            notify_home(
                self.db,
                {
                    "event": kind,
                    "active": True,
                    "user_id": user_id,
                    "name": name,
                    "title": title,
                    "message": message,
                    "latitude": latitude,
                    "longitude": longitude,
                    "map_url": (
                        f"https://maps.apple.com/?ll={latitude:.5f},{longitude:.5f}"
                        if latitude is not None and longitude is not None
                        else None
                    ),
                    "at": now.isoformat() + "Z",
                },
            )
        return event

    @staticmethod
    def _words(
        kind: str, name: str, message: str, lat: float | None, lon: float | None
    ) -> tuple[str, str]:
        where = (
            f"\nMap: https://maps.apple.com/?ll={lat:.5f},{lon:.5f}&q={name.replace(' ', '+')}"
            if lat is not None and lon is not None
            else ""
        )
        extra = f"\n{message}" if message else ""
        if kind == "sos":
            return f"SOS from {name}", f"{name} needs help now.{extra}{where}"
        if kind == "crash":
            return (
                f"Possible crash: {name}",
                f"{name}'s phone felt a hard impact while driving and they didn't answer.{extra}{where}",
            )
        if kind == "ring":
            # message is "@<their id> <their name>".
            target = message.split(" ", 1)[1] if " " in message else "someone"
            return (
                f"{name} is ringing {target}'s phone",
                f"{target}, {name} is trying to reach you. Please check in.",
            )
        if kind == "checkin":
            # Only "I'm OK" now: someone ended their SOS or crash alert.
            return f"{name} is safe", f"{name} is safe. Their alert was cancelled."
        if kind == "low_battery":
            return f"{name}'s phone is low", f"{name}'s phone battery is low.{extra}"
        return f"{name} is speeding", f"{name} is driving fast.{extra}{where}"

    async def check_point(
        self,
        user_id: int,
        *,
        latitude: float,
        longitude: float,
        battery_pct: float | None,
        previous_battery: float | None,
        speed_kmh: float | None,
        at: datetime,
    ) -> None:
        """Low battery and speeding, from a new location report."""
        if (
            battery_pct is not None
            and battery_pct <= LOW_BATTERY_PCT
            and (previous_battery is None or previous_battery > LOW_BATTERY_PCT)
        ):
            await self.record(user_id, "low_battery", message=f"{int(battery_pct)}% left.", at=at)
        limit = await self._speed_limit_kmh()
        if limit and speed_kmh is not None and speed_kmh > limit:
            mph = speed_kmh / 1.609344
            await self.record(
                user_id,
                "speeding",
                latitude=latitude,
                longitude=longitude,
                message=f"{round(mph)} mph ({round(speed_kmh)} km/h).",
                at=at,
            )

    async def _speed_limit_kmh(self) -> float:
        setting = await SettingsService.get(self.db, "speed_alert_kmh")
        try:
            return float(setting.value) if setting is not None and setting.value else 0.0
        except ValueError:
            return 0.0


#: Which "who gets mine" category each safety-event kind belongs to.
EVENT_CATEGORY = {
    "sos": "safety",
    "crash": "safety",
    "checkin": "safety",
    "low_battery": "low_battery",
    "flight": "flights",
    "quiet": "quiet",
    "weather": "weather",
}


async def alert_picks(db, senders) -> dict[tuple[int, str], set[int]]:
    """(sender, category) -> the people they picked, for senders who picked any."""
    from app.models.garagetracker import AlertRecipient

    senders = list(set(senders))
    if not senders:
        return {}
    rows = (
        await db.scalars(select(AlertRecipient).where(AlertRecipient.user_id.in_(senders)))
    ).all()
    picked: dict[tuple[int, str], set[int]] = {}
    for row in rows:
        picked.setdefault((row.user_id, row.category), set()).add(row.contact_user_id)
    return picked


def gets_alert(picked: dict, viewer_id: int | None, sender_id: int, category: str) -> bool:
    """Whether the viewer gets this sender's alert of this category."""
    if viewer_id is None or sender_id == viewer_id:
        return True
    chosen = picked.get((sender_id, category))
    return chosen is None or viewer_id in chosen


async def hide_private_alerts(db, viewer_id: int | None, events: list) -> list:
    """Drop alerts the sender didn't pick the viewer to get ("who gets mine")."""
    picked = await alert_picks(db, [e.user_id for e in events])
    return [
        e
        for e in events
        if e.kind not in EVENT_CATEGORY
        or gets_alert(picked, viewer_id, e.user_id, EVENT_CATEGORY[e.kind])
    ]
