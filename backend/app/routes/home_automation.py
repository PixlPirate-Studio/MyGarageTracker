"""Home Assistant and Homebridge: SOS and the family's locations for a wall tablet.

Authenticated with a widget API key (Settings > Widget keys on the website),
sent as the X-API-Key header. Read-only, and only what that person could see.

- GET /api/home/sos     {"active": true, "state": 1, "names": [...]}: for a
  Home Assistant binary sensor or a Homebridge contact sensor.
- GET /api/home/family  everyone's position, battery, place and SOS: for
  Home Assistant sensors, or the website's wall page (/wall#key=...).
- GET/PUT /api/home/settings  the Home Assistant webhook (admins, signed in).
"""

from datetime import datetime, timedelta

from fastapi import APIRouter, Depends, HTTPException, Request
from pydantic import BaseModel
from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.user import User
from app.models.widget_api_key import WidgetApiKey
from app.services.auth import require_auth
from app.services.widget_auth import (
    WIDGET_RATE_LIMIT,
    require_widget_key,
    widget_key_func,
    widget_limiter,
)
from app.utils.datetime_utils import utc_now

router = APIRouter(prefix="/api/home", tags=["Home automation"])

#: An SOS older than this without "I'm safe" still shows, but as stale.
OPEN_FOR = timedelta(hours=6)


class HomePerson(BaseModel):
    user_id: int
    name: str
    first_name: str
    avatar_url: str | None = None
    marker_color: str | None = None
    latitude: float
    longitude: float
    updated: datetime
    speed_kmh: float | None = None
    battery_pct: float | None = None
    at_place: str | None = None
    #: Only their rough area is shared, or they paused sharing.
    approximate: bool = False
    sos: bool = False


class HomeAlert(BaseModel):
    id: int
    user_id: int
    name: str
    kind: str
    message: str
    latitude: float | None
    longitude: float | None
    created_at: datetime


class HomeFamily(BaseModel):
    people: list[HomePerson]
    alerts: list[HomeAlert]
    sos_active: bool
    #: 1 when anyone needs help, else 0 (handy for Homebridge).
    state: int


class HomeSOS(BaseModel):
    active: bool
    state: int
    names: list[str]
    message: str


async def _open_alerts(db: AsyncSession, user: User) -> list[HomeAlert]:
    from app.models.garagetracker import SafetyEvent
    from app.services.driver_profile_service import shown_name
    from app.services.safety_service import visible_user_ids

    visible = await visible_user_ids(db, user)
    since = utc_now().replace(tzinfo=None) - OPEN_FOR
    rows = (
        await db.scalars(
            select(SafetyEvent)
            .where(
                SafetyEvent.kind.in_(("sos", "crash")),
                SafetyEvent.resolved_at.is_(None),
                SafetyEvent.created_at >= since,
                SafetyEvent.user_id.in_(list(visible)),
            )
            .order_by(SafetyEvent.created_at.desc())
        )
    ).all()
    from app.services.safety_service import hide_private_alerts

    rows = await hide_private_alerts(db, user.id, list(rows))
    out = []
    for e in rows:
        who = await db.get(User, e.user_id)
        out.append(
            HomeAlert(
                id=e.id,
                user_id=e.user_id,
                name=await shown_name(db, who) if who else "Someone",
                kind=e.kind,
                message=e.message,
                latitude=e.latitude,
                longitude=e.longitude,
                created_at=e.created_at,
            )
        )
    return out


@router.get("/family", response_model=HomeFamily)
@widget_limiter.limit(WIDGET_RATE_LIMIT, key_func=widget_key_func)
async def home_family(
    request: Request,
    user_key: tuple[User, WidgetApiKey] = Depends(require_widget_key),
    db: AsyncSession = Depends(get_db),
) -> HomeFamily:
    from app.routes.tracking import _live_people

    user, _ = user_key
    alerts = await _open_alerts(db, user)
    in_trouble = {a.user_id for a in alerts}
    people = [
        HomePerson(
            user_id=p.driver.user_id,
            name=p.driver.name,
            first_name=p.driver.name.split(" ")[0],
            avatar_url=p.driver.avatar_url,
            marker_color=p.driver.marker_color,
            latitude=p.latitude,
            longitude=p.longitude,
            updated=p.timestamp,
            speed_kmh=p.speed_kmh,
            battery_pct=p.battery_pct,
            at_place=p.at_place,
            approximate=p.paused or p.approximate,
            sos=p.driver.user_id in in_trouble,
        )
        for p in await _live_people(db, user)
    ]
    await db.commit()
    return HomeFamily(
        people=people, alerts=alerts, sos_active=bool(alerts), state=1 if alerts else 0
    )


@router.get("/sos", response_model=HomeSOS)
@widget_limiter.limit(WIDGET_RATE_LIMIT, key_func=widget_key_func)
async def home_sos(
    request: Request,
    user_key: tuple[User, WidgetApiKey] = Depends(require_widget_key),
    db: AsyncSession = Depends(get_db),
) -> HomeSOS:
    user, _ = user_key
    alerts = await _open_alerts(db, user)
    names = sorted({a.name for a in alerts})
    if not alerts:
        message = "Everyone's OK"
    elif len(names) == 1:
        message = (
            f"{names[0]} needs help" if alerts[0].kind == "sos" else f"{names[0]} may have crashed"
        )
    else:
        message = f"{', '.join(names)} need help"
    return HomeSOS(active=bool(alerts), state=1 if alerts else 0, names=names, message=message)


class HomeSettings(BaseModel):
    webhook_url: str = ""


@router.get("/settings", response_model=HomeSettings)
async def get_home_settings(
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> HomeSettings:
    from app.services.home_webhook import SETTING
    from app.services.settings_service import SettingsService

    row = await SettingsService.get(db, SETTING)
    return HomeSettings(webhook_url=(row.value or "") if row is not None else "")


@router.put("/settings", response_model=HomeSettings)
async def set_home_settings(
    payload: HomeSettings,
    db: AsyncSession = Depends(get_db),
    current_user: User | None = Depends(require_auth),
) -> HomeSettings:
    from app.services.auth import acts_as_admin
    from app.services.home_webhook import SETTING
    from app.services.settings_service import SettingsService

    if not acts_as_admin(current_user):
        raise HTTPException(status_code=403, detail="Only an admin can change this")
    url = payload.webhook_url.strip()
    if url and not url.startswith(("http://", "https://")):
        raise HTTPException(
            status_code=422, detail="The webhook must start with http:// or https://"
        )
    await SettingsService.set(db, SETTING, url[:500])
    await db.commit()
    return HomeSettings(webhook_url=url[:500])
