"""Whose vehicle it is (GarageTracker).

* ``GET /api/vehicles/{vin}/person``  who it belongs to (or null)
* ``PUT /api/vehicles/{vin}/person``  set it: {"user_id": 3} or {"user_id": null}
"""

from fastapi import APIRouter, Depends, HTTPException
from pydantic import BaseModel
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import VehiclePerson
from app.models.user import User
from app.services.auth import get_vehicle_or_403, require_auth
from app.utils.datetime_utils import utc_now

router = APIRouter(prefix="/api/vehicles", tags=["Vehicle person"])


class VehiclePersonOut(BaseModel):
    vin: str
    user_id: int | None = None
    name: str | None = None


class VehiclePersonIn(BaseModel):
    user_id: int | None = None


async def _out(db: AsyncSession, vin: str, user_id: int | None) -> VehiclePersonOut:
    from app.services.driver_profile_service import shown_name

    if user_id is None:
        return VehiclePersonOut(vin=vin)
    user = await db.get(User, user_id)
    return VehiclePersonOut(
        vin=vin, user_id=user_id, name=await shown_name(db, user) if user else None
    )


@router.get("/{vin}/person", response_model=VehiclePersonOut)
async def get_vehicle_person(
    vin: str,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> VehiclePersonOut:
    vehicle = await get_vehicle_or_403(vin, current_user, db)
    row = await db.get(VehiclePerson, vehicle.vin)
    return await _out(db, vehicle.vin, row.user_id if row else None)


@router.put("/{vin}/person", response_model=VehiclePersonOut)
async def set_vehicle_person(
    vin: str,
    payload: VehiclePersonIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> VehiclePersonOut:
    vehicle = await get_vehicle_or_403(vin, current_user, db, require_write=True)
    row = await db.get(VehiclePerson, vehicle.vin)
    if payload.user_id is None:
        if row is not None:
            await db.delete(row)
    else:
        person = await db.get(User, payload.user_id)
        if person is None or not person.is_active:
            raise HTTPException(status_code=404, detail="That person isn't in your family")
        if row is None:
            db.add(VehiclePerson(vin=vehicle.vin, user_id=payload.user_id))
        else:
            row.user_id = payload.user_id
            row.updated_at = utc_now()
    await db.commit()
    return await _out(db, vehicle.vin, payload.user_id)
