"""GarageTracker nudges: tap a preset reaction ("Love you!", "Drive safe",
a snowball in winter) and it pops up with an animation on their phone.

There is deliberately no free text: nothing anyone types travels between
people, which keeps the app safe for kids and out of the messaging business.
"""

from __future__ import annotations

from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, status
from pydantic import BaseModel, Field
from sqlalchemy import func, select, update
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import Nudge
from app.models.user import User
from app.services.auth import require_auth
from app.services.driver_profile_service import DriverProfileService
from app.services.safety_service import visible_user_ids
from app.services.settings_service import SettingsService
from app.utils.datetime_utils import utc_now

router = APIRouter(tags=["Nudges"])

#: The only things that can be sent.
NUDGE_KINDS = (
    "love",
    "hug",
    "thumbs_up",
    "drive_safe",
    "come_home",
    "proud",
    "miss_you",
    "snowball",
    "pumpkin",
    "fireworks",
    "flowers",
    "slow_down",
    "pick_me_up",
    "be_safe",
    "on_my_way",
)
#: Per sender and receiver.
MAX_PER_HOUR = 20


class NudgeIn(BaseModel):
    to_user_id: int
    kind: str = Field(pattern="^(" + "|".join(NUDGE_KINDS) + ")$")


class NudgeOut(BaseModel):
    id: int
    from_user_id: int
    from_name: str
    from_avatar_url: str | None = None
    to_user_id: int
    kind: str
    created_at: datetime


def _signed_in(user: User | None) -> User:
    if user is None:
        raise HTTPException(
            status.HTTP_409_CONFLICT, "Turn on sign-in so each person has their own account."
        )
    return user


async def _out(db: AsyncSession, rows: list[Nudge]) -> list[NudgeOut]:
    infos = await DriverProfileService(db).driver_infos({n.from_user_id for n in rows})
    return [
        NudgeOut(
            id=n.id,
            from_user_id=n.from_user_id,
            from_name=infos[n.from_user_id].name if n.from_user_id in infos else "Someone",
            from_avatar_url=infos[n.from_user_id].avatar_url if n.from_user_id in infos else None,
            to_user_id=n.to_user_id,
            kind=n.kind,
            created_at=n.created_at,
        )
        for n in rows
    ]


@router.post("/api/nudges", response_model=NudgeOut, status_code=201)
async def send_nudge(
    payload: NudgeIn,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> NudgeOut:
    user = _signed_in(current_user)
    if not await SettingsService.get_bool(db, "nudges_enabled", True):
        raise HTTPException(status.HTTP_403_FORBIDDEN, "Nudges are turned off for your family.")
    if payload.to_user_id == user.id or payload.to_user_id not in await visible_user_ids(db, user):
        raise HTTPException(status.HTTP_404_NOT_FOUND, "Person not found")
    now = utc_now().replace(tzinfo=None)
    recent = await db.scalar(
        select(func.count()).where(
            Nudge.from_user_id == user.id,
            Nudge.to_user_id == payload.to_user_id,
            Nudge.created_at > now - timedelta(hours=1),
        )
    )
    if (recent or 0) >= MAX_PER_HOUR:
        raise HTTPException(
            status.HTTP_429_TOO_MANY_REQUESTS, "That's a lot of nudges. Try again later."
        )
    nudge = Nudge(
        from_user_id=user.id, to_user_id=payload.to_user_id, kind=payload.kind, created_at=now
    )
    db.add(nudge)
    # Keep a month of them.
    old = (await db.scalars(select(Nudge).where(Nudge.created_at < now - timedelta(days=30)))).all()
    for row in old:
        await db.delete(row)
    await db.commit()
    await db.refresh(nudge)
    return (await _out(db, [nudge]))[0]


@router.get("/api/nudges/inbox", response_model=list[NudgeOut])
async def my_nudges(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> list[NudgeOut]:
    """Nudges sent to you that you haven't seen yet (newest last)."""
    user = _signed_in(current_user)
    rows = (
        await db.scalars(
            select(Nudge)
            .where(Nudge.to_user_id == user.id, Nudge.seen_at.is_(None))
            .order_by(Nudge.created_at)
            .limit(50)
        )
    ).all()
    return await _out(db, list(rows))


@router.post("/api/nudges/seen", status_code=204)
async def nudges_seen(
    db: AsyncSession = Depends(get_db), current_user: User | None = Depends(require_auth)
) -> None:
    user = _signed_in(current_user)
    await db.execute(
        update(Nudge)
        .where(Nudge.to_user_id == user.id, Nudge.seen_at.is_(None))
        .values(seen_at=utc_now().replace(tzinfo=None))
    )
    await db.commit()
