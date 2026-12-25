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
from app.utils.datetime_utils import utc_now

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
    #: When alerts are sent. Left out = unchanged (on create: every day, all day).
    #: Days are Monday first, e.g. "1111100" for weekdays; null for every day.
    alert_days: str | None = Field(default=None, pattern=r"^[01]{7}$")
    #: Minutes after midnight; both null for all day.
    alert_start_min: int | None = Field(default=None, ge=0, le=1439)
    alert_end_min: int | None = Field(default=None, ge=0, le=1440)


class PlaceOut(BaseModel):
    id: int
    name: str
    latitude: float
    longitude: float
    radius_m: int
    notify: bool
    alert_days: str | None = None
    alert_start_min: int | None = None
    alert_end_min: int | None = None
    #: VINs of vehicles inside it right now.
    vehicles_inside: list[str] = Field(default_factory=list)


class PlaceEventOut(BaseModel):
    id: int
    #: The vehicle, for a vehicle event (or a person's, when they were in one).
    vin: str | None = None
    vehicle_name: str | None = None
    #: The person, for a person's own (phone) event.
    user_id: int | None = None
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
    vin: str | None = None
    user_id: int | None = None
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
        alert_days=place.alert_days,
        alert_start_min=place.alert_start_min,
        alert_end_min=place.alert_end_min,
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
        alert_days=payload.alert_days,
        alert_start_min=payload.alert_start_min,
        alert_end_min=payload.alert_end_min,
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
    # Older clients (and the website) don't send the schedule; keep it then.
    for field in ("alert_days", "alert_start_min", "alert_end_min"):
        if field in payload.model_fields_set:
            setattr(place, field, getattr(payload, field))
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
    events = (
        []
        if not names
        else list(
            (
                await db.execute(
                    select(PlaceEvent)
                    .where(PlaceEvent.vin.in_(list(names)))
                    .order_by(PlaceEvent.at.desc())
                    .limit(limit)
                )
            ).scalars()
        )
    )
    out = await _events_out(db, events, names)
    out += await _person_events_out(db, current_user, None, None, None, limit, names)
    out.sort(key=lambda e: e.at, reverse=True)
    return out[:limit]


async def _visible_people(db: AsyncSession, current_user: User | None) -> set[int]:
    from app.services.safety_service import visible_user_ids

    return await visible_user_ids(db, current_user)


async def _person_events_out(
    db: AsyncSession,
    current_user: User | None,
    user_id: int | None,
    start: datetime | None,
    end: datetime | None,
    limit: int,
    vehicle_names: dict[str, str],
) -> list[PlaceEventOut]:
    """People's own arrivals/departures (not already covered by a vehicle event)."""
    from app.models.garagetracker import PersonPlaceEvent

    people = await _visible_people(db, current_user) if user_id is None else {user_id}
    if not people:
        return []
    query = select(PersonPlaceEvent).where(PersonPlaceEvent.user_id.in_(list(people)))
    if user_id is None:
        # In a tracked vehicle the vehicle's event already says who.
        query = query.where(PersonPlaceEvent.vin.is_(None))
    if start is not None and end is not None:
        query = query.where(PersonPlaceEvent.at >= start, PersonPlaceEvent.at < end)
    rows = list(
        (await db.execute(query.order_by(PersonPlaceEvent.at.desc()).limit(limit))).scalars()
    )
    place_names = {p.id: p.name for p in (await db.execute(select(Place))).scalars()}
    infos = await DriverProfileService(db).driver_infos({r.user_id for r in rows})
    return [
        PlaceEventOut(
            id=-r.id,  # negative: keeps person and vehicle event ids apart
            vin=r.vin,
            vehicle_name=vehicle_names.get(r.vin) if r.vin else None,
            user_id=r.user_id,
            place_id=r.place_id,
            place_name=place_names.get(r.place_id, "a place"),
            kind=r.kind,
            driver_name=infos[r.user_id].name if r.user_id in infos else None,
            at=r.at,
        )
        for r in rows
    ]


# ---------------------------------------------------------------------------
# Trip timeline
# ---------------------------------------------------------------------------


@router.get("/api/tracking/history", response_model=HistoryResponse)
async def get_history(
    vin: str | None = Query(default=None, min_length=1, max_length=17),
    user_id: int | None = Query(default=None, description="A person instead of a vehicle"),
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
    """One vehicle's (or one person's) route for a day, with stops, totals and place events."""
    if (vin is None) == (user_id is None):
        raise HTTPException(status_code=422, detail="Give either vin or user_id")
    start = datetime.combine(day, datetime.min.time()) + timedelta(minutes=tz_offset_minutes)
    end = start + timedelta(days=1)

    vehicle = None
    if vin is not None:
        vehicle = await get_vehicle_or_403(vin.upper().strip(), current_user, db)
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
    else:
        from app.models.garagetracker import PersonPoint

        if user_id not in await _visible_people(db, current_user):
            raise HTTPException(status_code=403, detail="This person isn't sharing their location")
        from app.services.privacy_service import record_views, sharing_state
        from app.services.safety_service import full_sharing_with

        if not await full_sharing_with(db, current_user, user_id):
            raise HTTPException(
                status_code=403, detail="Location history isn't shared in your group"
            )

        if (await sharing_state(db, user_id)).paused and (
            current_user is None or current_user.id != user_id
        ):
            raise HTTPException(status_code=403, detail="This person paused sharing")
        await record_views(db, current_user.id if current_user else None, {user_id})
        await db.commit()
        person_rows = (
            (
                await db.execute(
                    select(PersonPoint)
                    .where(
                        PersonPoint.user_id == user_id,
                        PersonPoint.timestamp >= start,
                        PersonPoint.timestamp < end,
                    )
                    .order_by(PersonPoint.timestamp)
                    .limit(MAX_POINTS)
                )
            )
            .scalars()
            .all()
        )
        points = [
            HistoryPoint(
                latitude=p.latitude,
                longitude=p.longitude,
                timestamp=p.timestamp,
                speed_kmh=p.speed_kmh,
            )
            for p in person_rows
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

    if vehicle is not None:
        vehicle_events = list(
            (
                await db.execute(
                    select(PlaceEvent)
                    .where(
                        PlaceEvent.vin == vehicle.vin, PlaceEvent.at >= start, PlaceEvent.at < end
                    )
                    .order_by(PlaceEvent.at)
                )
            ).scalars()
        )
        events = await _events_out(db, vehicle_events, {vehicle.vin: vehicle.nickname})
    else:
        events = await _person_events_out(db, current_user, user_id, start, end, 500, {})
        events.sort(key=lambda e: e.at)

    return HistoryResponse(
        vin=vehicle.vin if vehicle else None,
        user_id=user_id,
        date=day,
        points=points,
        stops=stops,
        events=events,
        distance_km=round(distance / 1000, 2),
        moving_seconds=moving,
        top_speed_kmh=round(top, 1) if top is not None else None,
    )


class PlaceSuggestion(BaseModel):
    latitude: float
    longitude: float
    #: Days someone stayed there in the last 30.
    days: int
    #: Who was there.
    names: list[str]


@router.get("/api/places/suggestions", response_model=list[PlaceSuggestion])
async def place_suggestions(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[PlaceSuggestion]:
    """Spots the family keeps going to that aren't saved places yet."""
    from app.models.garagetracker import PersonPoint
    from app.services.places_service import distance_m
    from app.services.safety_service import full_sharing_with

    people = [
        uid
        for uid in await _visible_people(db, current_user)
        if await full_sharing_with(db, current_user, uid)
    ]
    if not people:
        return []
    since = utc_now().replace(tzinfo=None) - timedelta(days=30)
    rows = (
        await db.execute(
            select(
                PersonPoint.user_id,
                PersonPoint.latitude,
                PersonPoint.longitude,
                PersonPoint.timestamp,
            )
            .where(
                PersonPoint.user_id.in_(people),
                PersonPoint.timestamp >= since,
                (PersonPoint.speed_kmh.is_(None)) | (PersonPoint.speed_kmh < 3),
            )
            .limit(50_000)
        )
    ).all()
    # About 200 m squares: which days, and who, stayed in each.
    cells: dict[tuple[int, int], dict] = {}
    for uid, lat, lon, ts in rows:
        key = (round(lat / 0.002), round(lon / 0.0025))
        cell = cells.setdefault(
            key, {"days": set(), "users": set(), "lat": 0.0, "lon": 0.0, "n": 0}
        )
        cell["days"].add(ts.date())
        cell["users"].add(uid)
        cell["lat"] += lat
        cell["lon"] += lon
        cell["n"] += 1
    places = (await db.scalars(select(Place))).all()
    found = []
    for cell in cells.values():
        if len(cell["days"]) < 3:
            continue
        lat, lon = cell["lat"] / cell["n"], cell["lon"] / cell["n"]
        if any(distance_m(lat, lon, p.latitude, p.longitude) <= p.radius_m + 150 for p in places):
            continue
        found.append((len(cell["days"]), lat, lon, cell["users"]))
    found.sort(key=lambda f: -f[0])
    infos = await DriverProfileService(db).driver_infos({u for f in found[:8] for u in f[3]})
    return [
        PlaceSuggestion(
            latitude=round(lat, 5),
            longitude=round(lon, 5),
            days=days,
            names=sorted(infos[u].name for u in users if u in infos),
        )
        for days, lat, lon, users in found[:8]
    ]


# ---------------------------------------------------------------------------
# Spot names (the website's "Kroger → Home")
# ---------------------------------------------------------------------------


class SpotName(BaseModel):
    name: str
    address: str | None = None


_spot_names: dict[str, SpotName] = {}


@router.get("/api/places/name", response_model=SpotName)
async def spot_name(
    lat: float = Query(..., ge=-90, le=90),
    lon: float = Query(..., ge=-180, le=180),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> SpotName:
    """A name for a spot: a saved place, else the business or street there.

    Looked up by the server (OpenStreetMap), so browsers never send family
    locations anywhere else. Remembered, and rate limited like the POI search.
    """
    for place in (await db.execute(select(Place))).scalars().all():
        if distance_m(lat, lon, place.latitude, place.longitude) <= place.radius_m:
            return SpotName(name=place.name)
    key = f"{lat:.4f},{lon:.4f}"
    if key in _spot_names:
        return _spot_names[key]
    import asyncio
    import time

    import httpx

    from app.routes import poi

    async with poi._nominatim_lock:
        wait_for = poi._NOMINATIM_MIN_INTERVAL_S - (time.monotonic() - poi._nominatim_last_call)
        if wait_for > 0:
            await asyncio.sleep(wait_for)
        poi._nominatim_last_call = time.monotonic()
    try:
        async with httpx.AsyncClient(timeout=5.0) as client:
            response = await client.get(
                "https://nominatim.openstreetmap.org/reverse",
                params={"lat": f"{lat:.5f}", "lon": f"{lon:.5f}", "format": "jsonv2", "zoom": "18"},
                headers={"User-Agent": poi.OSM_USER_AGENT},
            )
            response.raise_for_status()
            data = response.json()
    except httpx.HTTPError, ValueError:
        return SpotName(name="A stop")
    a = data.get("address") or {}
    street = " ".join(str(x) for x in (a.get("house_number"), a.get("road")) if x)
    town = a.get("town") or a.get("city") or a.get("village")
    name = data.get("name") or street or a.get("neighbourhood") or town or "A stop"
    address = ", ".join(x for x in (street, town, a.get("state")) if x) or None
    result = SpotName(name=name, address=address)
    if len(_spot_names) > 5000:
        _spot_names.clear()
    _spot_names[key] = result
    return result
