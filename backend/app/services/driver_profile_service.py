"""Driver profiles (GarageTracker): photo, map marker choice, who drives what."""

from __future__ import annotations

import io
import logging
import secrets
from dataclasses import dataclass
from pathlib import Path

from fastapi import HTTPException
from PIL import Image, ImageOps, UnidentifiedImageError
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

# Imported for its side effect: it registers the HEIC opener with Pillow, so
# iPhone photos can be used as driver photos.
import app.services.photo_service  # noqa: F401
from app.config import settings
from app.models.garagetracker import (
    MARKER_ICONS,
    MARKER_STYLES,
    PhoneTrackerDriver,
    UserMapProfile,
    VehicleLastDriver,
)
from app.models.user import User
from app.utils.datetime_utils import utc_now

logger = logging.getLogger(__name__)

AVATAR_SIZE = 256
MAX_AVATAR_BYTES = 20 * 1024 * 1024


def avatar_dir() -> Path:
    return settings.data_dir / "avatars"


@dataclass(frozen=True)
class DriverInfo:
    user_id: int
    name: str
    avatar_url: str | None
    marker_style: str
    marker_icon: str
    marker_color: str | None
    share_location: bool = True
    marker_image_url: str | None = None


def account_name(user: User) -> str:
    """The account's own name: its full name, else its login."""
    return (user.full_name or "").strip() or user.username


def display_name(user: User, profile: UserMapProfile | None = None) -> str:
    """The name to show: the person's chosen display name, else the account name."""
    chosen = (profile.display_name or "").strip() if profile else ""
    return chosen or account_name(user)


async def shown_name(db: AsyncSession, user: User) -> str:
    return display_name(user, await db.get(UserMapProfile, user.id))


def avatar_url(user_id: int, filename: str | None) -> str | None:
    if not filename:
        return None
    # The file name changes with every upload, so it doubles as a cache buster.
    return f"/api/profile/avatars/{user_id}?v={Path(filename).stem}"


def marker_image_url(user_id: int, filename: str | None) -> str | None:
    if not filename:
        return None
    return f"/api/profile/marker-images/{user_id}?v={Path(filename).stem}"


def to_driver_info(user: User, profile: UserMapProfile | None) -> DriverInfo:
    return DriverInfo(
        user_id=user.id,
        name=display_name(user, profile),
        avatar_url=avatar_url(user.id, profile.avatar_filename if profile else None),
        marker_style=profile.marker_style if profile else "icon",
        marker_icon=profile.marker_icon if profile else "auto",
        marker_color=profile.marker_color if profile else None,
        share_location=profile.share_location if profile else True,
        marker_image_url=marker_image_url(
            user.id, profile.marker_image_filename if profile else None
        ),
    )


class DriverProfileService:
    def __init__(self, db: AsyncSession):
        self.db = db

    async def get_profile(self, user_id: int) -> UserMapProfile | None:
        return await self.db.get(UserMapProfile, user_id)

    async def get_or_create_profile(self, user_id: int) -> UserMapProfile:
        profile = await self.get_profile(user_id)
        if profile is None:
            profile = UserMapProfile(
                user_id=user_id, marker_style="icon", marker_icon="auto", share_location=True
            )
            self.db.add(profile)
            await self.db.flush()
        return profile

    async def update_marker(
        self, user_id: int, style: str, icon: str, color: str | None
    ) -> UserMapProfile:
        if style not in MARKER_STYLES:
            raise HTTPException(status_code=422, detail=f"Unknown marker style {style!r}")
        if icon not in MARKER_ICONS:
            raise HTTPException(status_code=422, detail=f"Unknown marker icon {icon!r}")
        profile = await self.get_or_create_profile(user_id)
        profile.marker_style = style
        profile.marker_icon = icon
        profile.marker_color = color
        profile.updated_at = utc_now()
        return profile

    async def save_avatar(self, user_id: int, contents: bytes) -> UserMapProfile:
        if not contents:
            raise HTTPException(status_code=400, detail="The file is empty")
        if len(contents) > MAX_AVATAR_BYTES:
            raise HTTPException(status_code=413, detail="The photo is too large (20 MB max)")
        try:
            with Image.open(io.BytesIO(contents)) as raw:
                image = ImageOps.exif_transpose(raw).convert("RGB")
        except (UnidentifiedImageError, OSError, ValueError) as err:
            raise HTTPException(
                status_code=400, detail="That file isn't a photo this server can read"
            ) from err
        image = ImageOps.fit(image, (AVATAR_SIZE, AVATAR_SIZE), method=Image.Resampling.LANCZOS)

        folder = avatar_dir()
        folder.mkdir(parents=True, exist_ok=True)
        filename = f"u{user_id}-{secrets.token_hex(6)}.jpg"
        try:
            image.save(folder / filename, format="JPEG", quality=88)
        except OSError as err:
            logger.error("Could not write driver photo: %s", err)
            raise HTTPException(
                status_code=500,
                detail="Could not save the photo. Check that the container can write to its data folder.",
            ) from err

        profile = await self.get_or_create_profile(user_id)
        old = profile.avatar_filename
        profile.avatar_filename = filename
        profile.updated_at = utc_now()
        if old and old != filename:
            (folder / Path(old).name).unlink(missing_ok=True)
        return profile

    async def save_marker_image(self, user_id: int, contents: bytes) -> UserMapProfile:
        """A person's own map icon: kept whole (not cropped), transparency kept."""
        if not contents:
            raise HTTPException(status_code=400, detail="The file is empty")
        if len(contents) > MAX_AVATAR_BYTES:
            raise HTTPException(status_code=413, detail="The picture is too large (20 MB max)")
        try:
            with Image.open(io.BytesIO(contents)) as raw:
                image = ImageOps.exif_transpose(raw).convert("RGBA")
        except (UnidentifiedImageError, OSError, ValueError) as err:
            raise HTTPException(
                status_code=400, detail="That file isn't a picture this server can read"
            ) from err
        image.thumbnail((AVATAR_SIZE, AVATAR_SIZE), Image.Resampling.LANCZOS)

        folder = avatar_dir()
        folder.mkdir(parents=True, exist_ok=True)
        filename = f"m{user_id}-{secrets.token_hex(6)}.png"
        try:
            image.save(folder / filename, format="PNG")
        except OSError as err:
            logger.error("Could not write map icon: %s", err)
            raise HTTPException(
                status_code=500,
                detail="Could not save the picture. Check that the container can write to its data folder.",
            ) from err

        profile = await self.get_or_create_profile(user_id)
        old = profile.marker_image_filename
        profile.marker_image_filename = filename
        profile.marker_style = "custom"
        profile.updated_at = utc_now()
        if old and old != filename:
            (folder / Path(old).name).unlink(missing_ok=True)
        return profile

    async def remove_marker_image(self, user_id: int) -> None:
        profile = await self.get_profile(user_id)
        if profile is None or not profile.marker_image_filename:
            return
        (avatar_dir() / Path(profile.marker_image_filename).name).unlink(missing_ok=True)
        profile.marker_image_filename = None
        if profile.marker_style == "custom":
            profile.marker_style = "photo" if profile.avatar_filename else "icon"
        profile.updated_at = utc_now()

    async def remove_avatar(self, user_id: int) -> None:
        profile = await self.get_profile(user_id)
        if profile is None or not profile.avatar_filename:
            return
        (avatar_dir() / Path(profile.avatar_filename).name).unlink(missing_ok=True)
        profile.avatar_filename = None
        profile.updated_at = utc_now()

    async def driver_infos(self, user_ids: set[int]) -> dict[int, DriverInfo]:
        if not user_ids:
            return {}
        users = (await self.db.execute(select(User).where(User.id.in_(user_ids)))).scalars().all()
        profiles = {
            p.user_id: p
            for p in (
                await self.db.execute(
                    select(UserMapProfile).where(UserMapProfile.user_id.in_(user_ids))
                )
            ).scalars()
        }
        return {u.id: to_driver_info(u, profiles.get(u.id)) for u in users}

    # --- phone tracker drivers -------------------------------------------------

    async def set_tracker_driver(
        self, device_id: str, user_id: int | None, *, vehicle_mode: str | None = None
    ) -> None:
        row = await self.db.get(PhoneTrackerDriver, device_id)
        if user_id is None:
            if row is not None:
                await self.db.delete(row)
            return
        if row is None:
            self.db.add(
                PhoneTrackerDriver(
                    device_id=device_id, user_id=user_id, vehicle_mode=vehicle_mode or "always"
                )
            )
        else:
            row.user_id = user_id
            if vehicle_mode is not None:
                row.vehicle_mode = vehicle_mode

    async def tracker_modes(self, device_ids: list[str]) -> dict[str, str]:
        if not device_ids:
            return {}
        rows = (
            await self.db.execute(
                select(PhoneTrackerDriver).where(PhoneTrackerDriver.device_id.in_(device_ids))
            )
        ).scalars()
        return {r.device_id: r.vehicle_mode for r in rows}

    async def tracker_drivers(self, device_ids: list[str]) -> dict[str, int]:
        if not device_ids:
            return {}
        rows = (
            await self.db.execute(
                select(PhoneTrackerDriver).where(PhoneTrackerDriver.device_id.in_(device_ids))
            )
        ).scalars()
        return {r.device_id: r.user_id for r in rows}

    # --- last driver -----------------------------------------------------------

    async def record_last_driver(self, vin: str, user_id: int) -> None:
        row = await self.db.get(VehicleLastDriver, vin)
        if row is None:
            self.db.add(VehicleLastDriver(vin=vin, user_id=user_id, seen_at=utc_now()))
        else:
            row.user_id = user_id
            row.seen_at = utc_now()

    async def last_drivers(self, vins: list[str]) -> dict[str, VehicleLastDriver]:
        if not vins:
            return {}
        rows = (
            await self.db.execute(select(VehicleLastDriver).where(VehicleLastDriver.vin.in_(vins)))
        ).scalars()
        return {r.vin: r for r in rows}
