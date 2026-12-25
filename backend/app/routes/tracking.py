"""Live tracking API (GarageTracker addition).

* ``GET  /api/tracking/live``                      latest position of every vehicle you can see
* ``POST /api/tracking/browser-ping``              send this browser's GPS fix for a vehicle (testing)
* ``GET/POST/DELETE /api/vehicles/{vin}/phone-trackers``  manage Traccar-protocol phone trackers
"""

import logging
from datetime import datetime
from decimal import Decimal
from typing import Literal

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel, Field
from sqlalchemy import Select, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.livelink_device import LiveLinkDevice
from app.models.location_point import LocationPoint
from app.models.user import User
from app.models.vehicle import Vehicle
from app.models.vehicle_share import VehicleShare
from app.schemas.vehicle import LenientVehicleType
from app.services.auth import (
    get_vehicle_for_owner_or_403,
    get_vehicle_or_403,
    require_auth,
    restricted_user,
)
from app.services.driver_profile_service import DriverInfo, DriverProfileService
from app.services.livelink_service import LiveLinkService
from app.services.location_service import LocationService
from app.services.settings_service import SettingsService
from app.services.traccar_service import TraccarService
from app.utils.datetime_utils import utc_now
from app.utils.request_scheme import get_external_base_url

logger = logging.getLogger(__name__)

router = APIRouter(tags=["Tracking"])


# ---------------------------------------------------------------------------
# Schemas
# ---------------------------------------------------------------------------


class Driver(BaseModel):
    """A person as the map and the vehicle tiles show them."""

    user_id: int
    name: str
    avatar_url: str | None = None
    #: Their own map icon, if they uploaded one (shown when marker_style is "custom").
    marker_image_url: str | None = None
    marker_style: str = "icon"
    marker_icon: str = "auto"
    marker_color: str | None = None
    #: When this person's phone (or browser) last reported for the vehicle.
    seen_at: datetime | None = None

    @classmethod
    def from_info(cls, info: DriverInfo, seen_at: datetime | None = None) -> Driver:
        return cls(
            user_id=info.user_id,
            name=info.name,
            avatar_url=info.avatar_url,
            marker_image_url=info.marker_image_url,
            marker_style=info.marker_style,
            marker_icon=info.marker_icon,
            marker_color=info.marker_color,
            seen_at=seen_at,
        )


class LivePosition(BaseModel):
    vin: str
    nickname: str
    year: int | None = None
    make: str | None = None
    model: str | None = None
    vehicle_type: LenientVehicleType | None = None
    latitude: float
    longitude: float
    timestamp: datetime
    speed_kmh: float | None = None
    heading: float | None = None
    source: str
    is_shared: bool = False
    vehicle_photo_url: str | None = None
    #: Who last reported this vehicle's location, if anyone is known.
    driver: Driver | None = None
    #: The reporting phone's battery, from its last update.
    phone_battery_pct: float | None = None
    #: Name of the place it's in right now ("Home"), if any.
    at_place: str | None = None


class LivePerson(BaseModel):
    """A person's own latest position (their phone), Life360-style."""

    driver: Driver
    latitude: float
    longitude: float
    timestamp: datetime
    speed_kmh: float | None = None
    battery_pct: float | None = None
    at_place: str | None = None
    #: The vehicle their last report also counted for, if any.
    in_vin: str | None = None
    #: Their own vehicle (Garage: "Whose is it?"), for the vehicle looks.
    car_vin: str | None = None
    #: They paused sharing: the position is only a rough area from before.
    paused: bool = False
    paused_until: datetime | None = None
    #: Only their rough area (about 2 km) is shared right now.
    approximate: bool = False


class LivePositionsResponse(BaseModel):
    positions: list[LivePosition] = Field(default_factory=list)
    vehicles_without_location: int = 0
    server_time: datetime
    #: The last known driver of every visible vehicle, positioned or not, by VIN.
    drivers: dict[str, Driver] = Field(default_factory=dict)
    #: Everyone on this server who shares their location and has reported.
    people: list[LivePerson] = Field(default_factory=list)


class BrowserPing(BaseModel):
    vin: str = Field(..., min_length=1, max_length=17)
    latitude: float = Field(..., ge=-90, le=90)
    longitude: float = Field(..., ge=-180, le=180)
    speed_ms: float | None = Field(default=None, ge=0, le=150)
    heading: float | None = Field(default=None, ge=0, le=360)
    altitude: float | None = Field(default=None, ge=-1000, le=20000)


class PhoneTrackerCreate(BaseModel):
    label: str | None = Field(default=None, max_length=100)
    #: Who carries this phone. Defaults to whoever adds it.
    driver_user_id: int | None = None


class PhoneTrackerDriverUpdate(BaseModel):
    driver_user_id: int | None = None
    #: "always", or "driving": only while moving at driving speed. Omit to keep.
    vehicle_mode: Literal["always", "driving"] | None = None


class PhoneTrackerCreateResponse(BaseModel):
    device_id: str
    label: str | None = None
    server_url: str = Field(..., description="Paste into Traccar Client's Server URL")
    identifier: str = Field(
        ..., description="Paste into Traccar Client's Device identifier (shown once)"
    )


class PhoneTracker(BaseModel):
    device_id: str
    label: str | None = None
    driver_user_id: int | None = None
    driver_name: str | None = None
    vehicle_mode: str = "always"
    last_seen: datetime | None = None
    created_at: datetime


class PhoneTrackerListResponse(BaseModel):
    trackers: list[PhoneTracker] = Field(default_factory=list)
    livelink_enabled: bool
    server_url: str


# ---------------------------------------------------------------------------
# Helpers
# ---------------------------------------------------------------------------


def _photo_url(vehicle: Vehicle) -> str | None:
    """Same URL the dashboard tiles use for the main photo."""
    if not vehicle.main_photo:
        return None
    from pathlib import Path

    return f"/api/vehicles/{vehicle.vin}/photos/{Path(vehicle.main_photo).name}"


async def _check_driver(db: AsyncSession, user_id: int | None) -> None:
    if user_id is None:
        return
    user = await db.get(User, user_id)
    if user is None or not user.is_active:
        raise HTTPException(status_code=422, detail="That person doesn't have an active account")


def _visible(query: Select[tuple[Vehicle]]) -> Select[tuple[Vehicle]]:
    """Active vehicles, plus archived ones the owner chose to keep visible."""
    return query.where(
        (Vehicle.archived_at.is_(None))
        | ((Vehicle.archived_at.isnot(None)) & (Vehicle.archived_visible.is_(True)))
    )


async def _visible_vehicles(db: AsyncSession, user: User | None) -> list[tuple[Vehicle, bool]]:
    """(vehicle, is_shared) for every vehicle the caller can see, like the dashboard."""
    me = restricted_user(user)
    if me is None:
        rows = (await db.execute(_visible(select(Vehicle)))).scalars().all()
        return [(v, False) for v in rows]
    owned = (
        (await db.execute(_visible(select(Vehicle).where(Vehicle.user_id == me.id))))
        .scalars()
        .all()
    )
    shared = (
        (
            await db.execute(
                _visible(
                    select(Vehicle)
                    .join(VehicleShare, VehicleShare.vehicle_vin == Vehicle.vin)
                    .where(VehicleShare.user_id == me.id)
                )
            )
        )
        .scalars()
        .all()
    )
    seen = {v.vin for v in owned}
    return [(v, False) for v in owned] + [(v, True) for v in shared if v.vin not in seen]


async def _ingest_url(request: Request, db: AsyncSession) -> str:
    configured = await SettingsService.get(db, "app_base_url")
    if configured and configured.value and configured.value.strip():
        base = configured.value.strip().rstrip("/")
    else:
        base = get_external_base_url(request)
    return f"{base}/api/v1/traccar"


async def _ensure_livelink_enabled(db: AsyncSession) -> None:
    """Phone trackers ride the LiveLink pipeline, which has a master switch."""
    if not await LiveLinkService(db).is_enabled():
        await SettingsService.set(db, "livelink_enabled", "true", category="livelink")


# ---------------------------------------------------------------------------
# Live map
# ---------------------------------------------------------------------------


@router.get("/api/tracking/live", response_model=LivePositionsResponse)
async def get_live_positions(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> LivePositionsResponse:
    """Latest known position of every vehicle the caller can see."""
    vehicles = await _visible_vehicles(db, current_user)
    service = LocationService(db)
    profiles = DriverProfileService(db)
    last = await profiles.last_drivers([v.vin for v, _ in vehicles])
    # Until someone has actually driven it, a vehicle shows its usual driver:
    # whoever carries its phone tracker, otherwise its owner.
    usual: dict[str, int] = {}
    waiting = [v.vin for v, _ in vehicles if v.vin not in last]
    # Whose vehicle it is (picked in the garage) comes first.
    from app.models.garagetracker import VehiclePerson

    if waiting:
        for row in (
            await db.scalars(select(VehiclePerson).where(VehiclePerson.vin.in_(waiting)))
        ).all():
            usual[row.vin] = row.user_id
    if waiting:
        tracker_rows = (
            await db.execute(
                select(LiveLinkDevice.device_id, LiveLinkDevice.vin).where(
                    LiveLinkDevice.vin.in_(waiting), LiveLinkDevice.kind == "traccar"
                )
            )
        ).all()
        carriers = await profiles.tracker_drivers([row.device_id for row in tracker_rows])
        for row in tracker_rows:
            if row.vin and row.device_id in carriers:
                usual.setdefault(row.vin, carriers[row.device_id])
        for vehicle, _ in vehicles:
            if vehicle.vin in waiting and vehicle.user_id is not None:
                usual.setdefault(vehicle.vin, vehicle.user_id)
    infos = await profiles.driver_infos(
        {row.user_id for row in last.values()} | set(usual.values())
    )
    drivers = {
        vin: Driver.from_info(infos[row.user_id], row.seen_at)
        for vin, row in last.items()
        if row.user_id in infos
    }
    for vin, user_id in usual.items():
        if user_id in infos:
            drivers[vin] = Driver.from_info(infos[user_id], None)
    vins = [v.vin for v, _ in vehicles]
    batteries: dict[str, float] = {}
    places_now: dict[str, str] = {}
    if vins:
        from app.models.garagetracker import Place, PlacePresence
        from app.models.vehicle_telemetry import VehicleTelemetryLatest

        for row in (
            await db.execute(
                select(VehicleTelemetryLatest.vin, VehicleTelemetryLatest.value).where(
                    VehicleTelemetryLatest.vin.in_(vins),
                    VehicleTelemetryLatest.param_key == "PHONE_BATTERY",
                )
            )
        ).all():
            batteries[row.vin] = float(row.value)
        for row in (
            await db.execute(
                select(PlacePresence.vin, Place.name)
                .join(Place, Place.id == PlacePresence.place_id)
                .where(PlacePresence.vin.in_(vins), PlacePresence.inside.is_(True))
            )
        ).all():
            places_now.setdefault(row.vin, row.name)
    positions: list[LivePosition] = []
    missing = 0
    for vehicle, is_shared in vehicles:
        if not vehicle.location_tracking_enabled:
            continue
        point: LocationPoint | None = await service.get_last_location(vehicle.vin)
        if point is None:
            missing += 1
            continue
        positions.append(
            LivePosition(
                vin=vehicle.vin,
                nickname=vehicle.nickname,
                year=vehicle.year,
                make=vehicle.make,
                model=vehicle.model,
                vehicle_type=vehicle.vehicle_type,  # pyright: ignore[reportArgumentType]  # lenient vocab reads the stored str
                latitude=float(point.latitude),
                longitude=float(point.longitude),
                timestamp=point.timestamp,
                speed_kmh=float(point.speed) if point.speed is not None else None,
                heading=float(point.heading) if point.heading is not None else None,
                source=point.source,
                is_shared=is_shared,
                vehicle_photo_url=_photo_url(vehicle),
                driver=drivers.get(vehicle.vin),
                phone_battery_pct=batteries.get(vehicle.vin),
                at_place=places_now.get(vehicle.vin),
            )
        )
    return LivePositionsResponse(
        positions=positions,
        vehicles_without_location=missing,
        server_time=utc_now(),
        drivers=drivers,
        people=await _live_people(db, current_user),
    )


async def _live_people(db: AsyncSession, current_user: User | None) -> list[LivePerson]:
    """Latest position of each person who shares their location."""
    from app.models.garagetracker import PersonPresence, Place
    from app.services.person_tracking_service import PersonTrackingService
    from app.services.safety_service import visible_user_ids

    people = PersonTrackingService(db)
    # Sharing people, narrowed to your circles once there are any; always you.
    sharing = await visible_user_ids(db, current_user)
    latest = await people.latest_points(sharing)
    if not latest:
        return []
    infos = await DriverProfileService(db).driver_infos(set(latest))
    places_now: dict[int, str] = {}
    for row in (
        await db.execute(
            select(PersonPresence.user_id, Place.name)
            .join(Place, Place.id == PersonPresence.place_id)
            .where(PersonPresence.user_id.in_(list(latest)), PersonPresence.inside.is_(True))
        )
    ).all():
        places_now.setdefault(row.user_id, row.name)
    from app.models.garagetracker import VehiclePerson
    from app.services.privacy_service import (
        FOREVER,
        Sharing,
        record_views,
        round_area,
        sharing_states,
    )

    states = await sharing_states(db, set(latest))
    own_car: dict[int, str] = {}
    for row in (
        await db.scalars(select(VehiclePerson).where(VehiclePerson.user_id.in_(list(latest))))
    ).all():
        own_car.setdefault(row.user_id, row.vin)
    await record_views(db, current_user.id if current_user else None, set(latest))
    out = []
    for uid, point in latest.items():
        if uid not in infos:
            continue
        state = states.get(uid, Sharing())
        hidden = state.paused or state.approximate
        out.append(
            LivePerson(
                driver=Driver.from_info(infos[uid], point.timestamp),
                latitude=round_area(point.latitude) if hidden else point.latitude,
                longitude=round_area(point.longitude) if hidden else point.longitude,
                timestamp=point.timestamp,
                speed_kmh=None if hidden else point.speed_kmh,
                battery_pct=point.battery_pct,
                at_place=None if hidden else places_now.get(uid),
                in_vin=None if hidden else point.vin,
                car_vin=own_car.get(uid),
                paused=state.paused,
                paused_until=(
                    state.paused_until
                    if state.paused_until is not None and state.paused_until < FOREVER
                    else None
                ),
                approximate=hidden,
            )
        )
    if current_user is not None:
        await db.commit()
    return out


@router.post("/api/tracking/browser-ping", status_code=204)
async def browser_ping(
    payload: BrowserPing,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    """Record this browser's GPS fix for a vehicle. Meant for testing the map."""
    vehicle = await get_vehicle_or_403(
        payload.vin.upper().strip(), current_user, db, require_write=True
    )
    if not vehicle.location_tracking_enabled:
        raise HTTPException(
            status_code=409, detail="Location tracking is turned off for this vehicle"
        )
    if current_user is not None:
        await DriverProfileService(db).record_last_driver(vehicle.vin, current_user.id)
    await LocationService(db).record_point(
        vin=vehicle.vin,
        device_id="browser",
        drive_session_id=None,
        timestamp=utc_now().replace(tzinfo=None),
        latitude=Decimal(str(round(payload.latitude, 6))),
        longitude=Decimal(str(round(payload.longitude, 6))),
        speed=Decimal(str(round(payload.speed_ms * 3.6, 2)))
        if payload.speed_ms is not None
        else None,
        heading=Decimal(str(round(payload.heading, 1))) if payload.heading is not None else None,
        altitude=Decimal(str(round(payload.altitude, 1))) if payload.altitude is not None else None,
        source="browser",
    )
    if current_user is not None:
        from app.services.person_tracking_service import PersonTrackingService

        await PersonTrackingService(db).record(
            current_user.id,
            payload.latitude,
            payload.longitude,
            utc_now().replace(tzinfo=None),
            speed_kmh=payload.speed_ms * 3.6 if payload.speed_ms is not None else None,
            battery_pct=None,
            source="browser",
            vin=vehicle.vin,
        )
    await db.commit()


# ---------------------------------------------------------------------------
# Phone trackers (owner only, like Torque sources)
# ---------------------------------------------------------------------------


@router.get("/api/vehicles/{vin}/phone-trackers", response_model=PhoneTrackerListResponse)
async def list_phone_trackers(
    vin: str,
    request: Request,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PhoneTrackerListResponse:
    vin = vin.upper().strip()
    await get_vehicle_for_owner_or_403(vin, current_user, db)
    devices = (
        (
            await db.execute(
                select(LiveLinkDevice)
                .where(LiveLinkDevice.vin == vin, LiveLinkDevice.kind == "traccar")
                .order_by(LiveLinkDevice.created_at.desc())
            )
        )
        .scalars()
        .all()
    )
    profiles = DriverProfileService(db)
    driver_ids = await profiles.tracker_drivers([d.device_id for d in devices])
    modes = await profiles.tracker_modes([d.device_id for d in devices])
    infos = await profiles.driver_infos(set(driver_ids.values()))
    return PhoneTrackerListResponse(
        trackers=[
            PhoneTracker(
                device_id=d.device_id,
                label=d.label,
                driver_user_id=driver_ids.get(d.device_id),
                driver_name=(
                    infos[driver_ids[d.device_id]].name
                    if driver_ids.get(d.device_id) in infos
                    else None
                ),
                vehicle_mode=modes.get(d.device_id, "always"),
                last_seen=d.last_seen,
                created_at=d.created_at,
            )
            for d in devices
        ],
        livelink_enabled=await LiveLinkService(db).is_enabled(),
        server_url=await _ingest_url(request, db),
    )


@router.post("/api/vehicles/{vin}/phone-trackers", response_model=PhoneTrackerCreateResponse)
async def create_phone_tracker(
    vin: str,
    payload: PhoneTrackerCreate,
    request: Request,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PhoneTrackerCreateResponse:
    vin = vin.upper().strip()
    await get_vehicle_for_owner_or_403(vin, current_user, db)
    driver_id = payload.driver_user_id
    if driver_id is None and current_user is not None:
        driver_id = current_user.id
    await _check_driver(db, driver_id)
    device, identifier = await TraccarService(db).create_source(vin, payload.label)
    await DriverProfileService(db).set_tracker_driver(device.device_id, driver_id)
    await _ensure_livelink_enabled(db)
    await db.commit()
    return PhoneTrackerCreateResponse(
        device_id=device.device_id,
        label=device.label,
        server_url=await _ingest_url(request, db),
        identifier=identifier,
    )


@router.delete("/api/vehicles/{vin}/phone-trackers/{device_id}", status_code=204)
async def delete_phone_tracker(
    vin: str,
    device_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    vin = vin.upper().strip()
    await get_vehicle_for_owner_or_403(vin, current_user, db)
    device = await LiveLinkService(db).get_device_by_id(device_id)
    if device is None or device.vin != vin or device.kind != "traccar":
        raise HTTPException(status_code=404, detail="Phone tracker not found")
    await db.delete(device)
    await db.commit()


@router.patch("/api/vehicles/{vin}/phone-trackers/{device_id}", status_code=204)
async def update_phone_tracker_driver(
    vin: str,
    device_id: str,
    payload: PhoneTrackerDriverUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    """Change who carries a phone tracker."""
    vin = vin.upper().strip()
    await get_vehicle_for_owner_or_403(vin, current_user, db)
    device = await LiveLinkService(db).get_device_by_id(device_id)
    if device is None or device.vin != vin or device.kind != "traccar":
        raise HTTPException(status_code=404, detail="Phone tracker not found")
    await _check_driver(db, payload.driver_user_id)
    await DriverProfileService(db).set_tracker_driver(
        device.device_id, payload.driver_user_id, vehicle_mode=payload.vehicle_mode
    )
    await db.commit()
