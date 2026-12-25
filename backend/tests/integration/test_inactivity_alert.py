"""A phone that usually checks in but has gone quiet sends one alert."""

from datetime import timedelta

import pytest
from sqlalchemy import select

from app.models.garagetracker import PersonPoint, WeatherNotice
from app.models.user import User
from app.services.routine_service import check_inactivity
from app.utils.datetime_utils import utc_now


@pytest.mark.asyncio
async def test_quiet_phone_alerts_once(db_session, test_user):
    user = await db_session.get(User, test_user["id"])
    now = utc_now().replace(tzinfo=None)
    last = now - timedelta(hours=8)
    # Checked in every day before going quiet.
    for days in range(0, 4):
        db_session.add(
            PersonPoint(
                user_id=user.id,
                latitude=39.9,
                longitude=-85.4,
                timestamp=last - timedelta(days=days),
                battery_pct=8,
                source="traccar",
            )
        )
    await db_session.commit()

    first = await check_inactivity(db_session, now=now)
    second = await check_inactivity(db_session, now=now)
    assert first >= 1
    assert second == 0
    notice = await db_session.scalar(
        select(WeatherNotice).where(WeatherNotice.alert_id.like(f"quiet:{user.id}:%"))
    )
    assert notice is not None
