"""The family's activity, for each phone to notify about as it chooses.

GET /api/activity?since=<ISO time>: arrivals and departures, low battery,
completed drives, flights, quiet phones, severe weather, SOS and crash
alerts, and "I'm safe", for the people you can see. Each phone decides which
categories and which people it wants notifications for (like Life360), so
the server sends everything except what a sender kept from them ("who gets mine").
"""

from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, Query
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import DriveSummary, PersonPlaceEvent, Place, SafetyEvent
from app.models.user import User
from app.services.auth import require_auth
from app.utils.datetime_utils import utc_now

router = APIRouter(prefix="/api/activity", tags=["Activity"])

#: The categories a phone can switch per person.
CATEGORIES = ("places", "low_battery", "drives", "flights", "quiet", "weather", "safety")


class ActivityItem(BaseModel):
    id: str
    #: One of CATEGORIES.
    category: str
    user_id: int
    name: str
    title: str
    body: str
    at: datetime


def _first(name: str) -> str:
    return name.split(" ")[0] if name else "Someone"


@router.get("", response_model=list[ActivityItem])
async def activity(
    since: datetime | None = Query(default=None),
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> list[ActivityItem]:
    if current_user is None:
        raise HTTPException(status_code=401, detail="Sign in first")
    from app.services.driver_profile_service import shown_name
    from app.services.safety_service import visible_user_ids

    now = utc_now().replace(tzinfo=None)
    start = since.replace(tzinfo=None) if since else now - timedelta(hours=6)
    start = max(start, now - timedelta(days=2))
    people = list(await visible_user_ids(db, current_user))
    names: dict[int, str] = {}
    for uid in people:
        user = await db.get(User, uid)
        names[uid] = await shown_name(db, user) if user else "Someone"

    items: list[ActivityItem] = []

    rows = (
        await db.execute(
            select(PersonPlaceEvent, Place.name)
            .join(Place, Place.id == PersonPlaceEvent.place_id)
            .where(PersonPlaceEvent.user_id.in_(people), PersonPlaceEvent.at > start)
        )
    ).all()
    for event, place in rows:
        who = _first(names.get(event.user_id, ""))
        arrived = event.kind == "arrived"
        items.append(
            ActivityItem(
                id=f"place-{event.id}",
                category="places",
                user_id=event.user_id,
                name=names.get(event.user_id, ""),
                title=f"{who} {'arrived at' if arrived else 'left'} {place}",
                body="",
                at=event.at,
            )
        )

    kinds = {
        "low_battery": "low_battery",
        "flight": "flights",
        "quiet": "quiet",
        "weather": "weather",
        "sos": "safety",
        "crash": "safety",
        "checkin": "safety",
    }
    from app.services.safety_service import hide_private_alerts

    events = (
        await db.scalars(
            select(SafetyEvent).where(
                SafetyEvent.user_id.in_(people),
                SafetyEvent.created_at > start,
                SafetyEvent.kind.in_(list(kinds)),
            )
        )
    ).all()
    for event in await hide_private_alerts(db, current_user.id, list(events)):
        who = _first(names.get(event.user_id, ""))
        title = {
            "low_battery": f"{who}'s phone battery is low",
            "flight": f"{who} landed",
            "quiet": f"{who}'s phone has gone quiet",
            "weather": f"Severe weather where {who} is",
            "sos": f"{who} needs help",
            "crash": f"{who} may have been in a crash",
            "checkin": f"{who} is safe",
        }[event.kind]
        items.append(
            ActivityItem(
                id=f"event-{event.id}",
                category=kinds[event.kind],
                user_id=event.user_id,
                name=names.get(event.user_id, ""),
                title=title,
                body=event.message,
                at=event.created_at,
            )
        )

    drives = (
        await db.scalars(
            select(DriveSummary).where(
                DriveSummary.user_id.in_(people), DriveSummary.ended_at > start
            )
        )
    ).all()
    for drive in drives:
        who = _first(names.get(drive.user_id, ""))
        miles = drive.distance_km / 1.609344
        items.append(
            ActivityItem(
                id=f"drive-{drive.id}",
                category="drives",
                user_id=drive.user_id,
                name=names.get(drive.user_id, ""),
                title=f"{who} finished a drive",
                body=f"{miles:.1f} mi · score {drive.score}",
                at=drive.ended_at,
            )
        )

    items.sort(key=lambda item: item.at)
    # "Who gets mine": drop places and drives their sender didn't pick us for.
    from app.services.safety_service import alert_picks, gets_alert

    picked = await alert_picks(db, [i.user_id for i in items])
    items = [i for i in items if gets_alert(picked, current_user.id, i.user_id, i.category)]
    return items
