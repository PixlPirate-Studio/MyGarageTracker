"""Places and trip timeline API (GarageTracker).

* ``GET/POST /api/places``, ``PUT/DELETE /api/places/{id}``   named spots with a radius
* ``GET /api/places/events``                                  recent arrivals and departures
* ``GET /api/tracking/history``                               one vehicle's day: route, stops, stats
"""

from datetime import date, datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import Place, PlaceEvent
from app.models.location_point import LocationPoint
from app.models.user import User
from app.routes.tracking import _visible_vehicles
from app.services.auth import get_vehicle_or_403, require_auth
from app.services.driver_profile_service import DriverProfileService
from app.services.places_service import distance_m

router = APIRouter(tags=["Places"])

#: Standing still at least this long counts as a stop on the timeline.
STOP_MIN_SECONDS = 5 * 60
#: Points within this distance of the stop's first point belong to the stop.
STOP_RADIUS_M = 120
MAX_POINTS = 20_000


# ---------------------------------------------------------------------------
# Schemas
# ---------------------------------------------------------------------------


class PlaceIn(BaseModel):
    name: str = Field(..., min_length=1, max_length=80)
    latitude: float = Field(..., ge=-90, le=90)
    longitude: float = Field(..., ge=-180, le=180)
    radius_m: int = Field(default=150, ge=30, le=5000)
    notify: bool = True


class PlaceOut(BaseModel):
    id: int
    name: str
    latitude: float
    longitude: float
    radius_m: int
    notify: bool
    #: VINs of vehicles inside it right now.
    vehicles_inside: list[str] = Field(default_factory=list)


class PlaceEventOut(BaseModel):
    id: int
    vin: str
    vehicle_name: str
    place_id: int
    place_name: str
    kind: str
    driver_name: str | None = None
    at: datetime


class HistoryPoint(BaseModel):
    latitude: float
    longitude: float
    timestamp: datetime
    speed_kmh: float | None = None


class HistoryStop(BaseModel):
    latitude: float
    longitude: float
    started_at: datetime
    ended_at: datetime
    place_name: str | None = None


class HistoryResponse(BaseModel):
    vin: str
    date: date
    points: list[HistoryPoint] = Field(default_factory=list)
    stops: list[HistoryStop] = Field(default_factory=list)
    events: list[PlaceEventOut] = Field(default_factory=list)
    distance_km: float = 0
    moving_seconds: int = 0
    top_speed_kmh: float | None = None


# ---------------------------------------------------------------------------
# Places
# ---------------------------------------------------------------------------


async def _place_out(db: AsyncSession, place: Place) -> PlaceOut:
    from app.models.garagetracker import PlacePresence

    inside = (
        await db.execute(
            select(PlacePresence.vin).where(
                PlacePresence.place_id == place.id, PlacePresence.inside.is_(True)
            )
        )
    ).scalars()
    return PlaceOut(
        id=place.id,
        name=place.name,
        latitude=place.latitude,
        longitude=place.longitude,
        radius_m=place.radius_m,
        notify=place.notify,
        vehicles_inside=list(inside),
    )


@router.get("/api/places", response_model=list[PlaceOut])
async def list_places(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[PlaceOut]:
    places = (await db.execute(select(Place).order_by(Place.name))).scalars().all()
    return [await _place_out(db, p) for p in places]


@router.post("/api/places", response_model=PlaceOut, status_code=201)
async def create_place(
    payload: PlaceIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PlaceOut:
    place = Place(
        name=payload.name.strip(),
        latitude=payload.latitude,
        longitude=payload.longitude,
        radius_m=payload.radius_m,
        notify=payload.notify,
        created_by=current_user.id if current_user else None,
    )
    db.add(place)
    await db.commit()
    await db.refresh(place)
    return await _place_out(db, place)


@router.put("/api/places/{place_id}", response_model=PlaceOut)
async def update_place(
    place_id: int,
    payload: PlaceIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PlaceOut:
    place = await db.get(Place, place_id)
    if place is None:
        raise HTTPException(status_code=404, detail="Place not found")
    place.name = payload.name.strip()
    place.latitude = payload.latitude
    place.longitude = payload.longitude
    place.radius_m = payload.radius_m
    place.notify = payload.notify
    await db.commit()
    return await _place_out(db, place)


@router.delete("/api/places/{place_id}", status_code=204)
async def delete_place(
    place_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    place = await db.get(Place, place_id)
    if place is None:
        raise HTTPException(status_code=404, detail="Place not found")
    from sqlalchemy import delete

    from app.models.garagetracker import PlacePresence

    # Explicit, so it works whether or not SQLite enforces the cascades.
    await db.execute(delete(PlaceEvent).where(PlaceEvent.place_id == place_id))
    await db.execute(delete(PlacePresence).where(PlacePresence.place_id == place_id))
    await db.delete(place)
    await db.commit()


async def _events_out(
    db: AsyncSession, events: list[PlaceEvent], names: dict[str, str]
) -> list[PlaceEventOut]:
    place_names = {p.id: p.name for p in (await db.execute(select(Place))).scalars()}
    infos = await DriverProfileService(db).driver_infos(
        {e.driver_user_id for e in events if e.driver_user_id is not None}
    )
    return [
        PlaceEventOut(
            id=e.id,
            vin=e.vin,
            vehicle_name=names.get(e.vin, e.vin),
            place_id=e.place_id,
            place_name=place_names.get(e.place_id, "a place"),
            kind=e.kind,
            driver_name=infos[e.driver_user_id].name if e.driver_user_id in infos else None,
            at=e.at,
        )
        for e in events
    ]


@router.get("/api/places/events", response_model=list[PlaceEventOut])
async def list_place_events(
    limit: int = Query(default=50, ge=1, le=500),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[PlaceEventOut]:
    """Recent arrivals and departures of the vehicles you can see, newest first."""
    vehicles = await _visible_vehicles(db, current_user)
    names = {v.vin: v.nickname for v, _ in vehicles}
    if not names:
        return []
    events = list(
        (
            await db.execute(
                select(PlaceEvent)
                .where(PlaceEvent.vin.in_(list(names)))
                .order_by(PlaceEvent.at.desc())
                .limit(limit)
            )
        ).scalars()
    )
    return await _events_out(db, events, names)


# ---------------------------------------------------------------------------
# Trip timeline
# ---------------------------------------------------------------------------


@router.get("/api/tracking/history", response_model=HistoryResponse)
async def get_history(
    vin: str = Query(..., min_length=1, max_length=17),
    day: date = Query(..., alias="date", description="The local day, YYYY-MM-DD"),
    tz_offset_minutes: int = Query(
        default=0,
        ge=-840,
        le=840,
        description="Minutes the viewer's clock is behind UTC (JS getTimezoneOffset)",
    ),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> HistoryResponse:
    """One vehicle's route for a day, with its stops, totals and place events."""
    vehicle = await get_vehicle_or_403(vin.upper().strip(), current_user, db)
    start = datetime.combine(day, datetime.min.time()) + timedelta(minutes=tz_offset_minutes)
    end = start + timedelta(days=1)

    rows = (
        (
            await db.execute(
                select(LocationPoint)
                .where(
                    LocationPoint.vin == vehicle.vin,
                    LocationPoint.timestamp >= start,
                    LocationPoint.timestamp < end,
                )
                .order_by(LocationPoint.timestamp)
                .limit(MAX_POINTS)
            )
        )
        .scalars()
        .all()
    )

    points = [
        HistoryPoint(
            latitude=float(p.latitude),
            longitude=float(p.longitude),
            timestamp=p.timestamp,
            speed_kmh=float(p.speed) if p.speed is not None else None,
        )
        for p in rows
    ]

    distance = 0.0
    moving = 0
    top: float | None = None
    for a, b in zip(points, points[1:], strict=False):
        step = distance_m(a.latitude, a.longitude, b.latitude, b.longitude)
        seconds = (b.timestamp - a.timestamp).total_seconds()
        # Skip GPS jumps and gaps (phone off, tunnel) so totals stay honest.
        if seconds <= 0 or seconds > 15 * 60 or step / seconds > 70:
            continue
        distance += step
        if step > 15:
            moving += int(seconds)
    for p in points:
        if p.speed_kmh is not None and (top is None or p.speed_kmh > top):
            top = p.speed_kmh

    places = (await db.execute(select(Place))).scalars().all()

    def place_for(lat: float, lon: float) -> str | None:
        for place in places:
            if distance_m(lat, lon, place.latitude, place.longitude) <= place.radius_m:
                return place.name
        return None

    stops: list[HistoryStop] = []
    i = 0
    while i < len(points):
        anchor = points[i]
        j = i
        while (
            j + 1 < len(points)
            and distance_m(
                anchor.latitude, anchor.longitude, points[j + 1].latitude, points[j + 1].longitude
            )
            <= STOP_RADIUS_M
        ):
            j += 1
        if (points[j].timestamp - anchor.timestamp).total_seconds() >= STOP_MIN_SECONDS:
            stops.append(
                HistoryStop(
                    latitude=anchor.latitude,
                    longitude=anchor.longitude,
                    started_at=anchor.timestamp,
                    ended_at=points[j].timestamp,
                    place_name=place_for(anchor.latitude, anchor.longitude),
                )
            )
            i = j + 1
        else:
            i += 1

    events = list(
        (
            await db.execute(
                select(PlaceEvent)
                .where(PlaceEvent.vin == vehicle.vin, PlaceEvent.at >= start, PlaceEvent.at < end)
                .order_by(PlaceEvent.at)
            )
        ).scalars()
    )

    return HistoryResponse(
        vin=vehicle.vin,
        date=day,
        points=points,
        stops=stops,
        events=await _events_out(db, events, {vehicle.vin: vehicle.nickname}),
        distance_km=round(distance / 1000, 2),
        moving_seconds=moving,
        top_speed_kmh=round(top, 1) if top is not None else None,
    )
