"""GarageTracker privacy controls: pausing, area-only sharing, "who looked
at me" and guest links.

- Pausing: while paused, the phone's reports are dropped (nothing is kept, and
  a vehicle it's in isn't moved by it either). The family sees "Paused".
- Area only: reports are kept rounded to about 2 km, and no place arrives or
  leaves are recorded, so a place name can't give the spot away.
- Views: each time someone's map shows another person, a view is noted (at
  most one per pair every 15 minutes), so people can see who looked.
- Guest links: a secret link that shows one person's live location until it
  expires. Only a hash of the secret is stored.

Each can be turned off for the family by an admin (settings below).
"""

from __future__ import annotations

import hashlib
import secrets
from dataclasses import dataclass
from datetime import datetime, timedelta

from sqlalchemy import delete, func, select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.garagetracker import LocationView, ShareLink, UserMapProfile
from app.services.settings_service import SettingsService
from app.utils.datetime_utils import utc_now

#: "Until I turn it back on".
FOREVER = datetime(2999, 1, 1)
#: About 2 km: what area-only sharing rounds to.
AREA_DEGREES = 0.02
#: One view per pair in this long.
VIEW_GAP = timedelta(minutes=15)
#: Views kept this long.
VIEW_KEEP = timedelta(days=30)

#: Family settings (admin) and their defaults.
SETTING_DEFAULTS = {
    "privacy_allow_pause": True,
    "privacy_allow_area": True,
    "privacy_view_log": True,
    "privacy_guest_links": True,
}


@dataclass
class Sharing:
    paused_until: datetime | None = None
    approx_until: datetime | None = None

    @property
    def paused(self) -> bool:
        return self.paused_until is not None

    @property
    def approximate(self) -> bool:
        return self.approx_until is not None


def round_area(value: float) -> float:
    return round(round(value / AREA_DEGREES) * AREA_DEGREES, 4)


def hash_token(token: str) -> str:
    return hashlib.sha256(token.encode()).hexdigest()


async def family_setting(db: AsyncSession, key: str) -> bool:
    return await SettingsService.get_bool(db, key, SETTING_DEFAULTS[key])


async def sharing_states(db: AsyncSession, user_ids: set[int]) -> dict[int, Sharing]:
    """Who has paused or is sharing their area only, right now."""
    if not user_ids:
        return {}
    now = utc_now().replace(tzinfo=None)
    allow_pause = await family_setting(db, "privacy_allow_pause")
    allow_area = await family_setting(db, "privacy_allow_area")
    out: dict[int, Sharing] = {}
    rows = await db.execute(
        select(
            UserMapProfile.user_id, UserMapProfile.paused_until, UserMapProfile.approx_until
        ).where(UserMapProfile.user_id.in_(user_ids))
    )
    for uid, paused, approx in rows.all():
        state = Sharing(
            paused_until=paused if allow_pause and paused is not None and paused > now else None,
            approx_until=approx if allow_area and approx is not None and approx > now else None,
        )
        if state.paused or state.approximate:
            out[uid] = state
    return out


async def sharing_state(db: AsyncSession, user_id: int) -> Sharing:
    return (await sharing_states(db, {user_id})).get(user_id, Sharing())


async def record_views(db: AsyncSession, viewer_id: int | None, viewed_ids: set[int]) -> None:
    """Note that viewer saw these people (not themselves), at most every 15 minutes."""
    if viewer_id is None:
        return
    others = {uid for uid in viewed_ids if uid != viewer_id}
    if not others or not await family_setting(db, "privacy_view_log"):
        return
    now = utc_now().replace(tzinfo=None)
    recent = set(
        (
            await db.scalars(
                select(LocationView.viewed_id).where(
                    LocationView.viewer_id == viewer_id,
                    LocationView.viewed_id.in_(others),
                    LocationView.at > now - VIEW_GAP,
                )
            )
        ).all()
    )
    for uid in others - recent:
        db.add(LocationView(viewer_id=viewer_id, viewed_id=uid, at=now))
    if others - recent:
        await db.execute(delete(LocationView).where(LocationView.at < now - VIEW_KEEP))


async def views_of(
    db: AsyncSession, user_id: int, since: datetime
) -> list[tuple[int, datetime, int]]:
    """(viewer, last time, times) for each person who looked at user_id since then."""
    rows = await db.execute(
        select(LocationView.viewer_id, func.max(LocationView.at), func.count())
        .where(LocationView.viewed_id == user_id, LocationView.at >= since)
        .group_by(LocationView.viewer_id)
        .order_by(func.max(LocationView.at).desc())
    )
    return [(uid, at, n) for uid, at, n in rows.all()]


async def new_share_link(
    db: AsyncSession, user_id: int, hours: float, label: str
) -> tuple[ShareLink, str]:
    token = secrets.token_urlsafe(18)
    now = utc_now().replace(tzinfo=None)
    await db.execute(delete(ShareLink).where(ShareLink.expires_at <= now))
    link = ShareLink(
        token_hash=hash_token(token),
        user_id=user_id,
        label=label.strip()[:60],
        created_at=now,
        expires_at=now + timedelta(hours=hours),
    )
    db.add(link)
    await db.flush()
    return link, token


async def find_share_link(db: AsyncSession, token: str) -> ShareLink | None:
    now = utc_now().replace(tzinfo=None)
    return await db.scalar(
        select(ShareLink).where(
            ShareLink.token_hash == hash_token(token), ShareLink.expires_at > now
        )
    )
