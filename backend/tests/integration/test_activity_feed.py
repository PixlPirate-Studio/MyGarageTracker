"""The family activity feed the app filters per person and category."""

import pytest

from app.models.garagetracker import SafetyEvent


@pytest.mark.asyncio
async def test_activity_feed_lists_events(client, auth_headers, test_user, db_session):
    db_session.add(SafetyEvent(user_id=test_user["id"], kind="low_battery", message="12%"))
    db_session.add(SafetyEvent(user_id=test_user["id"], kind="flight", message="About 600 mi"))
    await db_session.commit()
    res = await client.get("/api/activity", headers=auth_headers)
    assert res.status_code == 200, res.text
    cats = {item["category"] for item in res.json()}
    assert {"low_battery", "flights"} <= cats


@pytest.mark.asyncio
async def test_activity_feed_needs_sign_in(client):
    assert (await client.get("/api/activity")).status_code in (401, 403)
