"""Home Assistant / Homebridge endpoints: a widget key reads the family and SOS."""

import pytest
from sqlalchemy import select

from app.models.garagetracker import SafetyEvent
from app.utils.datetime_utils import utc_now


@pytest.mark.asyncio
async def test_home_endpoints_need_a_key(client):
    assert (await client.get("/api/home/sos")).status_code in (401, 400)
    assert (await client.get("/api/home/family")).status_code in (401, 400)


@pytest.mark.asyncio
async def test_home_sos_with_widget_key(client, auth_headers, test_user, db_session):
    made = await client.post(
        "/api/auth/me/widget-keys", json={"name": "Wall tablet"}, headers=auth_headers
    )
    if made.status_code == 400:
        pytest.skip("Widget keys need sign-in turned on")
    assert made.status_code == 201, made.text
    key = made.json()["secret"]
    headers = {"X-API-Key": key}

    quiet = await client.get("/api/home/sos", headers=headers)
    assert quiet.status_code == 200
    # Clear any open alerts left by other tests first.
    for e in (
        await db_session.scalars(select(SafetyEvent).where(SafetyEvent.resolved_at.is_(None)))
    ).all():
        e.resolved_at = utc_now().replace(tzinfo=None)
    await db_session.commit()
    assert (await client.get("/api/home/sos", headers=headers)).json()["active"] is False

    sent = await client.post(
        "/api/safety/sos",
        json={"kind": "sos", "latitude": 39.9, "longitude": -85.4},
        headers=auth_headers,
    )
    assert sent.status_code == 200, sent.text
    sos = (await client.get("/api/home/sos", headers=headers)).json()
    assert sos["active"] is True and sos["state"] == 1
    family = (await client.get("/api/home/family", headers=headers)).json()
    assert family["sos_active"] is True
    assert family["alerts"][0]["kind"] == "sos"

    ok = await client.post(f"/api/safety/events/{sent.json()['id']}/ok", headers=auth_headers)
    assert ok.status_code == 200
    assert (await client.get("/api/home/sos", headers=headers)).json()["active"] is False
