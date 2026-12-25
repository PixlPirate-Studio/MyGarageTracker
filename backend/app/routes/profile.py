"""Driver profile API (GarageTracker).

* ``GET    /api/profile/me``              your photo and map marker choice
* ``PUT    /api/profile/me/marker``       change how you appear on the map
* ``POST   /api/profile/me/avatar``       upload a driver photo (any phone photo, HEIC too)
* ``DELETE /api/profile/me/avatar``       remove it
* ``GET    /api/profile/avatars/{id}``    a person's driver photo
* ``GET    /api/profile/people``          everyone who can be picked as a driver
"""

import re
from datetime import datetime
from pathlib import Path
from typing import Literal

from fastapi import APIRouter, Depends, File, HTTPException, Request, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.user import User
from app.services.auth import acts_as_admin, require_auth
from app.services.driver_profile_service import (
    DriverInfo,
    DriverProfileService,
    account_name,
    avatar_dir,
    to_driver_info,
)

router = APIRouter(prefix="/api/profile", tags=["Driver profile"])

MarkerStyle = Literal["photo", "avatar", "vehicle_photo", "make", "icon", "custom"]
MarkerIcon = Literal["auto", "car", "truck", "suv", "motorcycle", "van", "bus", "bicycle", "walk"]
_HEX = re.compile(r"^#[0-9a-fA-F]{6}$")


class DriverProfile(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None
    #: Your own map icon, when you've uploaded one.
    marker_image_url: str | None = None
    #: One of MarkerStyle / MarkerIcon; plain strings on the way out so an
    #: unexpected stored value is shown, not a 500.
    marker_style: str
    marker_icon: str
    marker_color: str | None = None
    share_location: bool = True
    #: Your chosen display name, or null when the account name is used.
    display_name: str | None = None
    #: The account's own name (full name, else login), shown as the default.
    account_name: str = ""
    #: Whether this person can manage the family (invite people, alert settings).
    is_admin: bool = False

    @classmethod
    def from_info(cls, info: DriverInfo) -> DriverProfile:
        return cls(
            user_id=info.user_id,
            name=info.name,
            avatar_url=info.avatar_url,
            marker_image_url=info.marker_image_url,
            marker_style=info.marker_style,
            marker_icon=info.marker_icon,
            marker_color=info.marker_color,
            share_location=info.share_location,
        )


class MarkerUpdate(BaseModel):
    marker_style: MarkerStyle
    marker_icon: MarkerIcon = "auto"
    marker_color: str | None = Field(default=None, description="#rrggbb, or null for automatic")

    @field_validator("marker_color")
    @classmethod
    def _color(cls, value: str | None) -> str | None:
        if value in (None, ""):
            return None
        if not _HEX.match(value):
            raise ValueError("Colour must look like #1a2b3c")
        return value.lower()


class NameUpdate(BaseModel):
    display_name: str | None = Field(
        default=None, max_length=60, description="Blank or null to use the account name"
    )


class SharingUpdate(BaseModel):
    share_location: bool


class MyTracker(BaseModel):
    device_id: str
    label: str | None = None
    vin: str | None = None
    vehicle_name: str | None = None
    last_seen: datetime | None = None


class MyTrackerCreate(BaseModel):
    label: str | None = Field(default=None, max_length=100)


class MyTrackerCreated(BaseModel):
    device_id: str
    server_url: str
    identifier: str


class Person(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None


class PeopleResponse(BaseModel):
    people: list[Person] = Field(default_factory=list)


def _signed_in(user: User | None) -> User:
    if user is None:
        raise HTTPException(
            status_code=409,
            detail="Turn on sign-in (Settings, System, Authentication Mode) to set up driver profiles.",
        )
    return user


async def _profile_response(db: AsyncSession, user: User) -> DriverProfile:
    profile = await DriverProfileService(db).get_profile(user.id)
    response = DriverProfile.from_info(to_driver_info(user, profile))
    response.display_name = (profile.display_name or None) if profile else None
    response.account_name = account_name(user)
    response.is_admin = acts_as_admin(user)
    return response


@router.get("/me", response_model=DriverProfile)
async def get_my_profile(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    return await _profile_response(db, _signed_in(current_user))


@router.put("/me/marker", response_model=DriverProfile)
async def update_my_marker(
    payload: MarkerUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    user = _signed_in(current_user)
    await DriverProfileService(db).update_marker(
        user.id, payload.marker_style, payload.marker_icon, payload.marker_color
    )
    await db.commit()
    return await _profile_response(db, user)


@router.post("/me/avatar", response_model=DriverProfile)
async def upload_my_avatar(
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    user = _signed_in(current_user)
    contents = await file.read()
    await DriverProfileService(db).save_avatar(user.id, contents)
    await db.commit()
    return await _profile_response(db, user)


@router.delete("/me/avatar", response_model=DriverProfile)
async def delete_my_avatar(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    user = _signed_in(current_user)
    await DriverProfileService(db).remove_avatar(user.id)
    await db.commit()
    return await _profile_response(db, user)


@router.post("/me/marker-image", response_model=DriverProfile)
async def upload_my_marker_image(
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    """Your own map icon: a picture just for the map, separate from your photo.

    Transparent PNGs keep their transparency. Turns the "My own icon" marker on.
    """
    user = _signed_in(current_user)
    contents = await file.read()
    await DriverProfileService(db).save_marker_image(user.id, contents)
    await db.commit()
    return await _profile_response(db, user)


@router.delete("/me/marker-image", response_model=DriverProfile)
async def delete_my_marker_image(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    user = _signed_in(current_user)
    await DriverProfileService(db).remove_marker_image(user.id)
    await db.commit()
    return await _profile_response(db, user)


@router.get("/marker-images/{user_id}")
async def get_marker_image(
    user_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> FileResponse:
    profile = await DriverProfileService(db).get_profile(user_id)
    if profile is None or not profile.marker_image_filename:
        raise HTTPException(status_code=404, detail="No map icon")
    path = avatar_dir() / Path(profile.marker_image_filename).name
    if not path.is_file():
        raise HTTPException(status_code=404, detail="No map icon")
    return FileResponse(
        path, media_type="image/png", headers={"Cache-Control": "private, max-age=604800"}
    )


@router.get("/avatars/{user_id}")
async def get_avatar(
    user_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> FileResponse:
    profile = await DriverProfileService(db).get_profile(user_id)
    if profile is None or not profile.avatar_filename:
        raise HTTPException(status_code=404, detail="No photo")
    path = avatar_dir() / Path(profile.avatar_filename).name
    if not path.is_file():
        raise HTTPException(status_code=404, detail="No photo")
    # The URL carries ?v=<file stem>, so a new photo is a new URL.
    return FileResponse(
        path, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=604800"}
    )


@router.get("/people", response_model=PeopleResponse)
async def list_people(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PeopleResponse:
    """Everyone with an active account, for picking who carries a phone tracker."""
    users = (
        (await db.execute(select(User).where(User.is_active.is_(True)).order_by(User.username)))
        .scalars()
        .all()
    )
    infos = await DriverProfileService(db).driver_infos({u.id for u in users})
    return PeopleResponse(
        people=[
            Person(user_id=i.user_id, name=i.name, avatar_url=i.avatar_url)
            for i in sorted(infos.values(), key=lambda i: i.name.lower())
        ]
    )


@router.put("/me/name", response_model=DriverProfile)
async def update_my_name(
    payload: NameUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    """Change the name others see. Your login (username) is not touched."""
    user = _signed_in(current_user)
    profile = await DriverProfileService(db).get_or_create_profile(user.id)
    profile.display_name = " ".join((payload.display_name or "").split()) or None
    await db.commit()
    return await _profile_response(db, user)


@router.put("/me/sharing", response_model=DriverProfile)
async def update_my_sharing(
    payload: SharingUpdate,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> DriverProfile:
    """Turn sharing your location with everyone else on this server on or off."""
    user = _signed_in(current_user)
    profile = await DriverProfileService(db).get_or_create_profile(user.id)
    profile.share_location = payload.share_location
    await db.commit()
    return await _profile_response(db, user)


@router.get("/me/trackers", response_model=list[MyTracker])
async def list_my_trackers(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[MyTracker]:
    """Every phone tracker you carry, whether or not it's on a vehicle."""
    from app.models.garagetracker import PhoneTrackerDriver
    from app.models.livelink_device import LiveLinkDevice
    from app.models.vehicle import Vehicle

    user = _signed_in(current_user)
    rows = (
        await db.execute(
            select(LiveLinkDevice, Vehicle.nickname)
            .join(PhoneTrackerDriver, PhoneTrackerDriver.device_id == LiveLinkDevice.device_id)
            .outerjoin(Vehicle, Vehicle.vin == LiveLinkDevice.vin)
            .where(PhoneTrackerDriver.user_id == user.id, LiveLinkDevice.kind == "traccar")
            .order_by(LiveLinkDevice.created_at.desc())
        )
    ).all()
    return [
        MyTracker(
            device_id=d.device_id,
            label=d.label,
            vin=d.vin,
            vehicle_name=nickname,
            last_seen=d.last_seen,
        )
        for d, nickname in rows
    ]


@router.post("/me/trackers", response_model=MyTrackerCreated)
async def create_my_tracker(
    payload: MyTrackerCreate,
    request: Request,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> MyTrackerCreated:
    """A phone tracker for you, not tied to a vehicle."""
    from app.routes.tracking import _ingest_url
    from app.services.traccar_service import TraccarService

    user = _signed_in(current_user)
    device, identifier = await TraccarService(db).create_source(None, payload.label or "My phone")
    await DriverProfileService(db).set_tracker_driver(device.device_id, user.id)
    await db.commit()
    return MyTrackerCreated(
        device_id=device.device_id, server_url=await _ingest_url(request, db), identifier=identifier
    )


class MyTrackerVehicle(BaseModel):
    #: The vehicle this phone also moves while you drive it, or null for none.
    vin: str | None = Field(default=None, max_length=17)


@router.put("/me/trackers/{device_id}/vehicle", response_model=MyTracker)
async def set_my_tracker_vehicle(
    device_id: str,
    payload: MyTrackerVehicle,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> MyTracker:
    """Let your phone also move a vehicle, only while you're driving it.

    You always show on the map as yourself; the vehicle only follows while
    the phone is moving at driving speed. Null stops it moving any vehicle.
    """
    from app.models.garagetracker import PhoneTrackerDriver
    from app.routes.tracking import _ensure_livelink_enabled
    from app.services.auth import get_vehicle_or_403
    from app.services.livelink_service import LiveLinkService

    user = _signed_in(current_user)
    link = await db.get(PhoneTrackerDriver, device_id)
    device = await LiveLinkService(db).get_device_by_id(device_id) if link else None
    if link is None or link.user_id != user.id or device is None:
        raise HTTPException(status_code=404, detail="Phone tracker not found")
    vehicle = None
    if payload.vin:
        vehicle = await get_vehicle_or_403(
            payload.vin.upper().strip(), current_user, db, require_write=True
        )
    device.vin = vehicle.vin if vehicle else None
    link.vehicle_mode = "driving"
    if vehicle:
        await _ensure_livelink_enabled(db)
    await db.commit()
    return MyTracker(
        device_id=device.device_id,
        label=device.label,
        vin=device.vin,
        vehicle_name=(
            vehicle.nickname
            or f"{vehicle.year or ''} {vehicle.make or ''} {vehicle.model or ''}".strip()
        )
        if vehicle
        else None,
        last_seen=device.last_seen,
    )


@router.delete("/me/trackers/{device_id}", status_code=204)
async def delete_my_tracker(
    device_id: str,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    """Remove one of your own phone trackers that isn't on a vehicle."""
    from app.models.garagetracker import PhoneTrackerDriver
    from app.services.livelink_service import LiveLinkService

    user = _signed_in(current_user)
    link = await db.get(PhoneTrackerDriver, device_id)
    device = await LiveLinkService(db).get_device_by_id(device_id) if link else None
    if link is None or link.user_id != user.id or device is None:
        raise HTTPException(status_code=404, detail="Phone tracker not found")
    if device.vin:
        raise HTTPException(
            status_code=409,
            detail="This phone is on a vehicle. Remove it from the vehicle's Phone trackers.",
        )
    await db.delete(link)
    await db.delete(device)
    await db.commit()
