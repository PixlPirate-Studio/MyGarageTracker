"""Life360-style features: SOS, check-ins, low battery, driving reports, circles."""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import delete

from app.models.garagetracker import (
    Circle,
    CircleMember,
    DriveSummary,
    PersonPoint,
    SafetyEvent,
)


@pytest.fixture
async def clean(db_session, test_user):
    async def wipe():
        await db_session.execute(delete(SafetyEvent))
        await db_session.execute(delete(DriveSummary))
        await db_session.execute(delete(CircleMember))
        await db_session.execute(delete(Circle))
        await db_session.execute(delete(PersonPoint).where(PersonPoint.user_id == test_user["id"]))
        await db_session.commit()

    await wipe()
    yield
    await wipe()


@pytest.mark.asyncio
async def test_sos_then_im_ok(client, auth_headers, test_user, clean):
    sos = await client.post(
        "/api/safety/sos", json={"latitude": 39.9, "longitude": -85.4}, headers=auth_headers
    )
    assert sos.status_code == 200, sos.text
    assert sos.json()["kind"] == "sos"
    events = (await client.get("/api/safety/events", headers=auth_headers)).json()
    assert [e["kind"] for e in events] == ["sos"]

    ok = await client.post(f"/api/safety/events/{sos.json()['id']}/ok", headers=auth_headers)
    assert ok.json()["resolved_at"] is not None
    kinds = [
        e["kind"] for e in (await client.get("/api/safety/events", headers=auth_headers)).json()
    ]
    assert sorted(kinds) == ["checkin", "sos"]


@pytest.mark.asyncio
async def test_low_battery_alert_once(client, auth_headers, test_user, clean):
    made = (
        await client.post("/api/profile/me/trackers", json={"label": "Phone"}, headers=auth_headers)
    ).json()
    base = int(datetime.now(UTC).timestamp()) - 300
    for offset, batt in ((0, "40"), (60, "14"), (120, "12")):
        r = await client.get(
            "/api/v1/traccar",
            params={
                "id": made["identifier"],
                "lat": "39.9",
                "lon": "-85.4",
                "timestamp": base + offset,
                "batt": batt,
            },
        )
        assert r.status_code == 200
    events = (await client.get("/api/safety/events", headers=auth_headers)).json()
    assert [e["kind"] for e in events] == ["low_battery"]
    await client.delete(f"/api/profile/me/trackers/{made['device_id']}", headers=auth_headers)


@pytest.mark.asyncio
async def test_driving_report(client, auth_headers, test_user, clean):
    start = datetime.now(UTC) - timedelta(hours=2)
    for i, (km, score, brakes) in enumerate(((10, 90, 1), (30, 70, 3))):
        r = await client.post(
            "/api/driving/trips",
            json={
                "client_id": f"trip-{i}",
                "started_at": (start + timedelta(minutes=30 * i)).isoformat(),
                "ended_at": (start + timedelta(minutes=30 * i + 20)).isoformat(),
                "distance_km": km,
                "max_speed_kmh": 100,
                "hard_brakes": brakes,
                "score": score,
            },
            headers=auth_headers,
        )
        assert r.status_code == 200, r.text
    # Sending the same trip again replaces it.
    await client.post(
        "/api/driving/trips",
        json={
            "client_id": "trip-0",
            "started_at": start.isoformat(),
            "ended_at": (start + timedelta(minutes=20)).isoformat(),
            "distance_km": 10,
            "hard_brakes": 1,
            "score": 90,
        },
        headers=auth_headers,
    )
    report = (await client.get("/api/driving/report", headers=auth_headers)).json()
    assert report["drives"] == 2
    assert report["distance_km"] == 40
    assert report["hard_brakes"] == 4
    assert report["score"] == 75  # (10*90 + 30*70) / 40


@pytest.mark.asyncio
async def test_circles_limit_who_you_see(client, auth_headers, test_user, clean, db_session):
    from app.models.user import User
    from tests._users import TEST_PASSWORD_HASH

    other = User(
        username="circle_other",
        email="circle_other@example.com",
        hashed_password=TEST_PASSWORD_HASH,
        is_active=True,
    )
    db_session.add(other)
    await db_session.commit()
    try:
        db_session.add(SafetyEvent(user_id=test_user["id"], kind="checkin", message="I'm OK."))
        # The other person too (recorded directly).
        db_session.add(SafetyEvent(user_id=other.id, kind="checkin", message=""))
        await db_session.commit()
        both = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert {e["user_id"] for e in both} == {test_user["id"], other.id}

        circle = (
            await client.post("/api/circles", json={"name": "Family"}, headers=auth_headers)
        ).json()
        assert [m["user_id"] for m in circle["members"]] == [test_user["id"]]
        # In a circle without them: they're hidden.
        mine = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert {e["user_id"] for e in mine} == {test_user["id"]}

        added = await client.post(
            f"/api/circles/{circle['id']}/members",
            json={"user_id": other.id},
            headers=auth_headers,
        )
        assert len(added.json()["members"]) == 2
        again = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert {e["user_id"] for e in again} == {test_user["id"], other.id}

        gone = await client.delete(f"/api/circles/{circle['id']}", headers=auth_headers)
        assert gone.status_code == 204
    finally:
        await db_session.execute(delete(SafetyEvent).where(SafetyEvent.user_id == other.id))
        await db_session.delete(other)
        await db_session.commit()


@pytest.mark.asyncio
async def test_speed_alert_setting(client, auth_headers, test_user, clean):
    saved = await client.put(
        "/api/safety/settings",
        json={"speed_alert_kmh": 120, "notify_safety_alerts": True, "notify_low_battery": False},
        headers=auth_headers,
    )
    assert saved.status_code in (200, 403)
    if saved.status_code == 200:
        assert saved.json()["speed_alert_kmh"] == 120
        await client.put(
            "/api/safety/settings",
            json={"speed_alert_kmh": 0, "notify_safety_alerts": True, "notify_low_battery": True},
            headers=auth_headers,
        )
