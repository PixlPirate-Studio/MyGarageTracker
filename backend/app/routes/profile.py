"""Driver profile API (GarageTracker).

* ``GET    /api/profile/me``              your photo and map marker choice
* ``PUT    /api/profile/me/marker``       change how you appear on the map
* ``POST   /api/profile/me/avatar``       upload a driver photo (any phone photo, HEIC too)
* ``DELETE /api/profile/me/avatar``       remove it
* ``GET    /api/profile/avatars/{id}``    a person's driver photo
* ``GET    /api/profile/people``          everyone who can be picked as a driver
"""

import re
from pathlib import Path
from typing import Literal

from fastapi import APIRouter, Depends, File, HTTPException, UploadFile
from fastapi.responses import FileResponse
from pydantic import BaseModel, Field, field_validator
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.user import User
from app.services.auth import require_auth
from app.services.driver_profile_service import (
    DriverInfo,
    DriverProfileService,
    avatar_dir,
    to_driver_info,
)

router = APIRouter(prefix="/api/profile", tags=["Driver profile"])

MarkerStyle = Literal["photo", "avatar", "vehicle_photo", "make", "icon"]
MarkerIcon = Literal["auto", "car", "truck", "suv", "motorcycle", "van"]
_HEX = re.compile(r"^#[0-9a-fA-F]{6}$")


class DriverProfile(BaseModel):
    user_id: int
    name: str
    avatar_url: str | None = None
    #: One of MarkerStyle / MarkerIcon; plain strings on the way out so an
    #: unexpected stored value is shown, not a 500.
    marker_style: str
    marker_icon: str
    marker_color: str | None = None

    @classmethod
    def from_info(cls, info: DriverInfo) -> DriverProfile:
        return cls(
            user_id=info.user_id,
            name=info.name,
            avatar_url=info.avatar_url,
            marker_style=info.marker_style,
            marker_icon=info.marker_icon,
            marker_color=info.marker_color,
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
    return DriverProfile.from_info(to_driver_info(user, profile))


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
