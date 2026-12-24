"""Places (GarageTracker): named spots with a radius, and arrive/leave alerts.

Every stored location point runs `PlacesService.evaluate`, which compares the
point with each place and records an "arrived" or "left" event when a vehicle
crosses a place's edge. A little hysteresis on leaving keeps GPS jitter at the
edge from flapping in and out.
"""

from __future__ import annotations

import logging
import math
from dataclasses import dataclass
from datetime import datetime

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.garagetracker import Place, PlaceEvent, PlacePresence, VehicleLastDriver
from app.models.user import User
from app.models.vehicle import Vehicle
from app.services.driver_profile_service import shown_name
from app.services.post_commit import after_commit

logger = logging.getLogger(__name__)

EARTH_RADIUS_M = 6_371_000
#: Leave only once this far past the edge (or 20% of the radius, if more).
LEAVE_MARGIN_M = 50


def alert_on(place: Place, at: datetime) -> bool:
    """Whether the place's alert schedule covers this moment (household time)."""
    from app.utils.household_time import household_datetime

    if place.alert_days is None and place.alert_start_min is None:
        return True
    local = household_datetime(at)
    days = place.alert_days
    if days and len(days) == 7 and days[local.weekday()] != "1":
        return False
    start, end = place.alert_start_min, place.alert_end_min
    if start is None or end is None:
        return True
    minute = local.hour * 60 + local.minute
    # A window past midnight (like 10 PM to 6 AM) wraps around.
    return start <= minute < end if start <= end else (minute >= start or minute < end)


def distance_m(lat1: float, lon1: float, lat2: float, lon2: float) -> float:
    """Great-circle distance in metres."""
    p1, p2 = math.radians(lat1), math.radians(lat2)
    dp, dl = p2 - p1, math.radians(lon2 - lon1)
    a = math.sin(dp / 2) ** 2 + math.cos(p1) * math.cos(p2) * math.sin(dl / 2) ** 2
    return 2 * EARTH_RADIUS_M * math.asin(math.sqrt(a))


@dataclass(frozen=True)
class Crossing:
    place_id: int
    place_name: str
    kind: str  # "arrived" | "left"
    notify: bool


class PlacesService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def list_places(self) -> list[Place]:
        return list((await self.db.execute(select(Place).order_by(Place.name))).scalars())

    async def evaluate(
        self, vin: str, latitude: float, longitude: float, at: datetime
    ) -> list[Crossing]:
        """Record arrivals/departures for one new point; queue their notifications."""
        places = await self.list_places()
        if not places:
            return []
        presence = {
            p.place_id: p
            for p in (
                await self.db.execute(select(PlacePresence).where(PlacePresence.vin == vin))
            ).scalars()
        }
        last_driver = await self.db.get(VehicleLastDriver, vin)
        driver_id = last_driver.user_id if last_driver else None

        crossings: list[Crossing] = []
        for place in places:
            d = distance_m(latitude, longitude, place.latitude, place.longitude)
            row = presence.get(place.id)
            was_inside = bool(row and row.inside)
            leave_at = place.radius_m + max(LEAVE_MARGIN_M, place.radius_m * 0.2)
            now_inside = d <= place.radius_m if not was_inside else d <= leave_at
            if row is None:
                # First sighting: remember where it is, but don't announce it.
                self.db.add(
                    PlacePresence(vin=vin, place_id=place.id, inside=now_inside, changed_at=at)
                )
                continue
            if now_inside == was_inside:
                continue
            row.inside = now_inside
            row.changed_at = at
            kind = "arrived" if now_inside else "left"
            self.db.add(
                PlaceEvent(vin=vin, place_id=place.id, kind=kind, driver_user_id=driver_id, at=at)
            )
            crossings.append(
                Crossing(place.id, place.name, kind, place.notify and alert_on(place, at))
            )

        to_send = [c for c in crossings if c.notify]
        if to_send:
            await self._queue_notifications(vin, driver_id, to_send)
        return crossings

    async def _queue_notifications(
        self, vin: str, driver_id: int | None, crossings: list[Crossing]
    ) -> None:
        vehicle = await self.db.get(Vehicle, vin)
        vehicle_name = (vehicle.nickname if vehicle else None) or vin
        who = None
        if driver_id is not None:
            user = await self.db.get(User, driver_id)
            if user is not None:
                who = await shown_name(self.db, user)
        messages = []
        for c in crossings:
            subject = f"{who} ({vehicle_name})" if who else vehicle_name
            verb = "arrived at" if c.kind == "arrived" else "left"
            messages.append(
                (f"{subject} {verb} {c.place_name}", f"{subject} {verb} {c.place_name}.")
            )

        async def _send(own: AsyncSession) -> None:
            from app.services.notifications.dispatcher import NotificationDispatcher

            dispatcher = NotificationDispatcher(own)
            for title, body in messages:
                await dispatcher.dispatch(event_type="place_alert", title=title, message=body)

        after_commit(self.db, _send, label=f"place alert for {vin}")


class PersonPlacesService:
    """Arrive/leave for people (their phones), like PlacesService for vehicles."""

    def __init__(self, db: AsyncSession):
        self.db = db

    async def evaluate(
        self, user_id: int, latitude: float, longitude: float, at: datetime, vin: str | None
    ) -> list[Crossing]:
        from app.models.garagetracker import PersonPlaceEvent, PersonPresence

        places = await PlacesService(self.db).list_places()
        if not places:
            return []
        presence = {
            p.place_id: p
            for p in (
                await self.db.execute(
                    select(PersonPresence).where(PersonPresence.user_id == user_id)
                )
            ).scalars()
        }
        crossings: list[Crossing] = []
        for place in places:
            d = distance_m(latitude, longitude, place.latitude, place.longitude)
            row = presence.get(place.id)
            was_inside = bool(row and row.inside)
            leave_at = place.radius_m + max(LEAVE_MARGIN_M, place.radius_m * 0.2)
            now_inside = d <= place.radius_m if not was_inside else d <= leave_at
            if row is None:
                self.db.add(
                    PersonPresence(
                        user_id=user_id, place_id=place.id, inside=now_inside, changed_at=at
                    )
                )
                continue
            if now_inside == was_inside:
                continue
            row.inside = now_inside
            row.changed_at = at
            kind = "arrived" if now_inside else "left"
            self.db.add(
                PersonPlaceEvent(user_id=user_id, place_id=place.id, kind=kind, vin=vin, at=at)
            )
            crossings.append(
                Crossing(place.id, place.name, kind, place.notify and alert_on(place, at))
            )

        # In a tracked vehicle, the vehicle's own alert already names them.
        to_send = [c for c in crossings if c.notify] if vin is None else []
        if to_send:
            user = await self.db.get(User, user_id)
            name = await shown_name(self.db, user) if user else "Someone"
            messages = [
                (
                    f"{name} {'arrived at' if c.kind == 'arrived' else 'left'} {c.place_name}",
                    f"{name} {'arrived at' if c.kind == 'arrived' else 'left'} {c.place_name}.",
                )
                for c in to_send
            ]

            async def _send(own: AsyncSession) -> None:
                from app.services.notifications.dispatcher import NotificationDispatcher

                dispatcher = NotificationDispatcher(own)
                for title, body in messages:
                    await dispatcher.dispatch(event_type="place_alert", title=title, message=body)

            after_commit(self.db, _send, label=f"place alert for user {user_id}")
        return crossings
