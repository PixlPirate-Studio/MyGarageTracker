"""GarageTracker: the family's pets and items.

- Pets: a photo and description kept ready. "Lost" sends an alert to the
  family with where it was last seen; "Found" ends it.
- Items: keys, a bag, a bike. With a GPS tracker on it (any Traccar-compatible
  one), its position updates by itself through /api/v1/traccar; without one,
  people mark where it was left.

Everyone in the family sees the same pets and items.
"""

from __future__ import annotations

import io
import logging
import secrets
from datetime import datetime
from pathlib import Path

from fastapi import APIRouter, Depends, File, HTTPException, Request, UploadFile, status
from fastapi.responses import FileResponse
from PIL import Image, ImageOps, UnidentifiedImageError
from pydantic import BaseModel, Field
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import Pet, TrackedItem
from app.models.livelink_device import LiveLinkDevice
from app.models.user import User
from app.services.auth import require_auth
from app.services.driver_profile_service import MAX_AVATAR_BYTES, avatar_dir, shown_name
from app.services.post_commit import after_commit
from app.utils.datetime_utils import utc_now

logger = logging.getLogger(__name__)
router = APIRouter(tags=["Pets and items"])

PET_KINDS = "^(dog|cat|bird|other)$"
ITEM_ICONS = "^(keys|bag|wallet|bike|luggage|backpack|other)$"
PHOTO_SIZE = 640


# MARK: - Pets


class PetIn(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    kind: str = Field(default="dog", pattern=PET_KINDS)
    description: str = Field(default="", max_length=500)


class PetOut(BaseModel):
    id: int
    name: str
    kind: str
    description: str
    photo_url: str | None = None
    lost_since: datetime | None = None
    lost_latitude: float | None = None
    lost_longitude: float | None = None


class LostIn(BaseModel):
    latitude: float | None = Field(default=None, ge=-90, le=90)
    longitude: float | None = Field(default=None, ge=-180, le=180)
    message: str = Field(default="", max_length=300)


def _pet_out(pet: Pet) -> PetOut:
    return PetOut(
        id=pet.id,
        name=pet.name,
        kind=pet.kind,
        description=pet.description,
        photo_url=(
            f"/api/pets/{pet.id}/photo?v={Path(pet.photo_filename).stem}"
            if pet.photo_filename
            else None
        ),
        lost_since=pet.lost_since,
        lost_latitude=pet.lost_latitude,
        lost_longitude=pet.lost_longitude,
    )


async def _pet(db: AsyncSession, pet_id: int) -> Pet:
    pet = await db.get(Pet, pet_id)
    if pet is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Pet not found")
    return pet


@router.get("/api/pets", response_model=list[PetOut])
async def list_pets(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[PetOut]:
    return [_pet_out(p) for p in (await db.scalars(select(Pet).order_by(Pet.name))).all()]


@router.post("/api/pets", response_model=PetOut, status_code=201)
async def add_pet(
    payload: PetIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PetOut:
    pet = Pet(
        name=payload.name.strip(),
        kind=payload.kind,
        description=payload.description.strip(),
        created_by=current_user.id if current_user else None,
    )
    db.add(pet)
    await db.commit()
    await db.refresh(pet)
    return _pet_out(pet)


@router.put("/api/pets/{pet_id}", response_model=PetOut)
async def change_pet(
    pet_id: int,
    payload: PetIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PetOut:
    pet = await _pet(db, pet_id)
    pet.name = payload.name.strip()
    pet.kind = payload.kind
    pet.description = payload.description.strip()
    await db.commit()
    return _pet_out(pet)


@router.delete("/api/pets/{pet_id}", status_code=204)
async def delete_pet(
    pet_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    pet = await _pet(db, pet_id)
    if pet.photo_filename:
        (avatar_dir() / Path(pet.photo_filename).name).unlink(missing_ok=True)
    await db.delete(pet)
    await db.commit()


@router.post("/api/pets/{pet_id}/photo", response_model=PetOut)
async def pet_photo(
    pet_id: int,
    file: UploadFile = File(...),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PetOut:
    pet = await _pet(db, pet_id)
    contents = await file.read()
    if not contents:
        raise HTTPException(status.HTTP_400_BAD_REQUEST, "The file is empty")
    if len(contents) > MAX_AVATAR_BYTES:
        raise HTTPException(status.HTTP_413_REQUEST_ENTITY_TOO_LARGE, "The picture is too large")
    try:
        with Image.open(io.BytesIO(contents)) as raw:
            image = ImageOps.exif_transpose(raw).convert("RGB")
    except (UnidentifiedImageError, OSError, ValueError) as err:
        raise HTTPException(
            status.HTTP_400_BAD_REQUEST, "That file isn't a picture this server can read"
        ) from err
    image.thumbnail((PHOTO_SIZE, PHOTO_SIZE), Image.Resampling.LANCZOS)
    folder = avatar_dir()
    folder.mkdir(parents=True, exist_ok=True)
    filename = f"pet{pet.id}-{secrets.token_hex(6)}.jpg"
    try:
        image.save(folder / filename, format="JPEG", quality=88)
    except OSError as err:
        logger.error("Could not write pet photo: %s", err)
        raise HTTPException(
            status.HTTP_500_INTERNAL_SERVER_ERROR, "Could not save the picture"
        ) from err
    if pet.photo_filename:
        (folder / Path(pet.photo_filename).name).unlink(missing_ok=True)
    pet.photo_filename = filename
    await db.commit()
    return _pet_out(pet)


@router.get("/api/pets/{pet_id}/photo")
async def get_pet_photo(
    pet_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> FileResponse:
    pet = await _pet(db, pet_id)
    path = avatar_dir() / Path(pet.photo_filename or "missing").name
    if not pet.photo_filename or not path.is_file():
        raise HTTPException(status.HTTP_404_NOT_FOUND, "No photo")
    return FileResponse(
        path, media_type="image/jpeg", headers={"Cache-Control": "private, max-age=604800"}
    )


def _send_later(db: AsyncSession, title: str, message: str) -> None:
    async def _send(own: AsyncSession) -> None:
        from app.services.notifications.dispatcher import NotificationDispatcher

        await NotificationDispatcher(own).dispatch(
            event_type="safety_alert", title=title, message=message
        )

    after_commit(db, _send, label="pet alert")


@router.post("/api/pets/{pet_id}/lost", response_model=PetOut)
async def pet_lost(
    pet_id: int,
    payload: LostIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PetOut:
    """Tell the family a pet is lost, with where it was last seen."""
    pet = await _pet(db, pet_id)
    pet.lost_since = utc_now().replace(tzinfo=None)
    pet.lost_latitude = payload.latitude
    pet.lost_longitude = payload.longitude
    who = await shown_name(db, current_user) if current_user else "Someone"
    where = (
        f" Last seen near {payload.latitude:.5f}, {payload.longitude:.5f}."
        if payload.latitude is not None and payload.longitude is not None
        else ""
    )
    details = f" {pet.description}" if pet.description else ""
    note = f" {payload.message.strip()}" if payload.message.strip() else ""
    _send_later(db, f"{pet.name} is lost", f"{who} says {pet.name} is lost.{note}{where}{details}")
    await db.commit()
    return _pet_out(pet)


@router.post("/api/pets/{pet_id}/found", response_model=PetOut)
async def pet_found(
    pet_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> PetOut:
    pet = await _pet(db, pet_id)
    was_lost = pet.lost_since is not None
    pet.lost_since = None
    pet.lost_latitude = None
    pet.lost_longitude = None
    if was_lost:
        who = await shown_name(db, current_user) if current_user else "Someone"
        _send_later(db, f"{pet.name} is home", f"{who} found {pet.name}. All safe.")
    await db.commit()
    return _pet_out(pet)


# MARK: - Items


class ItemIn(BaseModel):
    name: str = Field(min_length=1, max_length=60)
    icon: str = Field(default="other", pattern=ITEM_ICONS)


class ItemSpot(BaseModel):
    latitude: float = Field(ge=-90, le=90)
    longitude: float = Field(ge=-180, le=180)


class ItemOut(BaseModel):
    id: int
    name: str
    icon: str
    latitude: float | None = None
    longitude: float | None = None
    seen_at: datetime | None = None
    battery_pct: float | None = None
    #: It has a GPS tracker (its position updates by itself).
    has_tracker: bool = False


class ItemTracker(BaseModel):
    """How to set up a GPS tracker for an item. Shown once."""

    server_url: str
    identifier: str


def _item_out(item: TrackedItem) -> ItemOut:
    return ItemOut(
        id=item.id,
        name=item.name,
        icon=item.icon,
        latitude=item.latitude,
        longitude=item.longitude,
        seen_at=item.seen_at,
        battery_pct=item.battery_pct,
        has_tracker=item.device_id is not None,
    )


async def _item(db: AsyncSession, item_id: int) -> TrackedItem:
    item = await db.get(TrackedItem, item_id)
    if item is None:
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Item not found")
    return item


@router.get("/api/items", response_model=list[ItemOut])
async def list_items(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[ItemOut]:
    rows = (await db.scalars(select(TrackedItem).order_by(TrackedItem.name))).all()
    return [_item_out(i) for i in rows]


@router.post("/api/items", response_model=ItemOut, status_code=201)
async def add_item(
    payload: ItemIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ItemOut:
    item = TrackedItem(
        name=payload.name.strip(),
        icon=payload.icon,
        created_by=current_user.id if current_user else None,
    )
    db.add(item)
    await db.commit()
    await db.refresh(item)
    return _item_out(item)


@router.put("/api/items/{item_id}", response_model=ItemOut)
async def change_item(
    item_id: int,
    payload: ItemIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ItemOut:
    item = await _item(db, item_id)
    item.name = payload.name.strip()
    item.icon = payload.icon
    await db.commit()
    return _item_out(item)


@router.post("/api/items/{item_id}/here", response_model=ItemOut)
async def item_here(
    item_id: int,
    payload: ItemSpot,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ItemOut:
    """Mark where an item was left (for items without a tracker)."""
    item = await _item(db, item_id)
    item.latitude = payload.latitude
    item.longitude = payload.longitude
    item.seen_at = utc_now().replace(tzinfo=None)
    await db.commit()
    return _item_out(item)


@router.post("/api/items/{item_id}/tracker", response_model=ItemTracker)
async def item_tracker(
    item_id: int,
    request: Request,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> ItemTracker:
    """Make (or replace) the GPS tracker identifier for an item."""
    from app.routes.tracking import _ingest_url
    from app.services.traccar_service import TraccarService

    item = await _item(db, item_id)
    if item.device_id:
        old = await db.get(LiveLinkDevice, item.device_id)
        if old is not None:
            await db.delete(old)
    device, identifier = await TraccarService(db).create_source(None, f"Item: {item.name}"[:100])
    item.device_id = device.device_id
    await db.commit()
    return ItemTracker(server_url=await _ingest_url(request, db), identifier=identifier)


@router.delete("/api/items/{item_id}", status_code=204)
async def delete_item(
    item_id: int,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> None:
    item = await _item(db, item_id)
    if item.device_id:
        device = await db.get(LiveLinkDevice, item.device_id)
        if device is not None:
            await db.delete(device)
    await db.delete(item)
    await db.commit()


async def record_item_report(
    db: AsyncSession,
    device_id: str,
    latitude: float,
    longitude: float,
    at: datetime,
    battery_pct: float | None,
) -> bool:
    """A GPS tracker on an item reported. Returns whether it was an item's."""
    item = await db.scalar(select(TrackedItem).where(TrackedItem.device_id == device_id))
    if item is None:
        return False
    item.latitude = latitude
    item.longitude = longitude
    item.seen_at = at
    if battery_pct is not None:
        item.battery_pct = battery_pct
    return True


__all__ = ["record_item_report", "router", "User"]
