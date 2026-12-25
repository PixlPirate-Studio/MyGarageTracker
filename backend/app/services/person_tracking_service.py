"""People tracking (GarageTracker): a person's own location history.

A phone tracker belongs to a person (its "driver"). Every report is stored as
a person point, so you can see where people are and have been, Life360-style.
When the tracker is also on a vehicle, the report counts for the vehicle too,
either always or only while driving (see `should_follow_vehicle`).
"""

from __future__ import annotations

import logging
from datetime import datetime, timedelta

from sqlalchemy import func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.garagetracker import PersonPoint, PhoneTrackerDriver, UserMapProfile
from app.models.location_point import LocationPoint
from app.services.places_service import PersonPlacesService

logger = logging.getLogger(__name__)

#: At or above this speed (km/h) the phone counts as in a vehicle.
DRIVING_KMH = 15.0
#: Keep following the vehicle this long after the last driving-speed report,
#: so red lights and parking still land on the vehicle.
FOLLOW_TAIL = timedelta(minutes=2)
#: A jump at least this far, this fast, between two reports is a flight.
FLIGHT_MIN_KM = 150.0
FLIGHT_MIN_KMH = 250.0


class PersonTrackingService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def record(
        self,
        user_id: int,
        latitude: float,
        longitude: float,
        timestamp: datetime,
        *,
        speed_kmh: float | None,
        battery_pct: float | None,
        source: str,
        vin: str | None,
    ) -> None:
        from app.services.privacy_service import round_area, sharing_state

        sharing = await sharing_state(self.db, user_id)
        if sharing.paused:
            # Paused: nothing is kept.
            return
        if sharing.approximate:
            latitude, longitude = round_area(latitude), round_area(longitude)
        last = (
            await self.db.execute(
                select(PersonPoint)
                .where(PersonPoint.user_id == user_id)
                .order_by(PersonPoint.timestamp.desc())
                .limit(1)
            )
        ).scalar()
        previous = last.battery_pct if last is not None else None
        if last is not None and not sharing.approximate:
            await self._check_flight(user_id, last, latitude, longitude, timestamp)
        self.db.add(
            PersonPoint(
                user_id=user_id,
                latitude=latitude,
                longitude=longitude,
                timestamp=timestamp,
                speed_kmh=speed_kmh,
                battery_pct=battery_pct,
                source=source[:10],
                vin=vin,
            )
        )
        # Area only: a place arrival would give the exact spot away.
        if not sharing.approximate:
            try:
                async with self.db.begin_nested():
                    await PersonPlacesService(self.db).evaluate(
                        user_id, latitude, longitude, timestamp, vin
                    )
            except Exception:
                logger.exception("Person place check failed for user %s", user_id)
        try:
            async with self.db.begin_nested():
                from app.services.safety_service import SafetyService

                await SafetyService(self.db).check_point(
                    user_id,
                    latitude=latitude,
                    longitude=longitude,
                    battery_pct=battery_pct,
                    previous_battery=previous,
                    speed_kmh=speed_kmh,
                    at=timestamp,
                )
        except Exception:
            logger.exception("Safety check failed for user %s", user_id)

    async def _check_flight(
        self, user_id: int, last: PersonPoint, latitude: float, longitude: float, at: datetime
    ) -> None:
        """Phones go quiet in flight. A report far away soon after the last one
        means a flight just landed: tell the family."""
        from app.services.places_service import distance_m

        hours = (at - last.timestamp).total_seconds() / 3600
        if hours <= 0 or hours > 20:
            return
        km = distance_m(last.latitude, last.longitude, latitude, longitude) / 1000
        if km < FLIGHT_MIN_KM or km / hours < FLIGHT_MIN_KMH:
            return
        from app.models.user import User
        from app.services.driver_profile_service import shown_name
        from app.services.post_commit import after_commit

        user = await self.db.get(User, user_id)
        name = await shown_name(self.db, user) if user else "Someone"
        miles = km / 1.609344
        from app.models.garagetracker import SafetyEvent

        self.db.add(
            SafetyEvent(
                user_id=user_id,
                kind="flight",
                latitude=latitude,
                longitude=longitude,
                message=f"About {miles:,.0f} mi from where their phone was.",
            )
        )

        async def _send(own: AsyncSession) -> None:
            from app.services.notifications.dispatcher import NotificationDispatcher

            await NotificationDispatcher(own).dispatch(
                event_type="flight_landed",
                title=f"{name} landed",
                message=f"{name}'s phone is back on, about {miles:,.0f} mi from where it was. Looks like a flight landed.",
            )

        after_commit(self.db, _send, label=f"flight landed for user {user_id}")

    async def should_follow_vehicle(
        self,
        link: PhoneTrackerDriver | None,
        vin: str,
        speed_kmh: float | None,
        timestamp: datetime,
    ) -> bool:
        """Does this report also count as the vehicle's position?"""
        mode = link.vehicle_mode if link is not None else "always"
        if mode != "driving":
            return True
        if speed_kmh is not None and speed_kmh >= DRIVING_KMH:
            return True
        last_fast = (
            await self.db.execute(
                select(func.max(LocationPoint.timestamp)).where(
                    LocationPoint.vin == vin,
                    LocationPoint.source == "traccar",
                    LocationPoint.speed >= DRIVING_KMH,
                )
            )
        ).scalar()
        return last_fast is not None and timestamp - last_fast <= FOLLOW_TAIL

    async def sharing_user_ids(self, user_ids: set[int]) -> set[int]:
        """Of these people, the ones who share their location (on unless turned off)."""
        if not user_ids:
            return set()
        off = set(
            (
                await self.db.execute(
                    select(UserMapProfile.user_id).where(
                        UserMapProfile.user_id.in_(user_ids),
                        UserMapProfile.share_location.is_(False),
                    )
                )
            ).scalars()
        )
        return user_ids - off

    async def latest_points(self, user_ids: set[int]) -> dict[int, PersonPoint]:
        if not user_ids:
            return {}
        newest = (
            select(PersonPoint.user_id, func.max(PersonPoint.timestamp).label("ts"))
            .where(PersonPoint.user_id.in_(user_ids))
            .group_by(PersonPoint.user_id)
            .subquery()
        )
        rows = (
            await self.db.execute(
                select(PersonPoint)
                .join(
                    newest,
                    (PersonPoint.user_id == newest.c.user_id)
                    & (PersonPoint.timestamp == newest.c.ts),
                )
                .order_by(PersonPoint.id.desc())
            )
        ).scalars()
        out: dict[int, PersonPoint] = {}
        for p in rows:
            out.setdefault(p.user_id, p)
        return out
