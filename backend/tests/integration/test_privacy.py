"""Pausing, area-only sharing, who looked, guest links, arrival rules, weather."""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import delete, select

from app.models.garagetracker import (
    ArrivalRule,
    LocationView,
    PersonPlaceEvent,
    PersonPoint,
    PersonPresence,
    Place,
    ShareLink,
    UserMapProfile,
    WeatherNotice,
)


@pytest.fixture
async def clean(db_session, test_user, non_admin_user):
    ids = [test_user["id"], non_admin_user["id"]]

    async def wipe():
        await db_session.execute(delete(ArrivalRule))
        await db_session.execute(delete(PersonPlaceEvent).where(PersonPlaceEvent.user_id.in_(ids)))
        await db_session.execute(delete(PersonPresence).where(PersonPresence.user_id.in_(ids)))
        await db_session.execute(delete(Place))
        await db_session.execute(delete(LocationView))
        await db_session.execute(delete(ShareLink))
        await db_session.execute(delete(WeatherNotice))
        await db_session.execute(delete(PersonPoint).where(PersonPoint.user_id.in_(ids)))
        for profile in (
            await db_session.scalars(select(UserMapProfile).where(UserMapProfile.user_id.in_(ids)))
        ).all():
            profile.paused_until = None
            profile.approx_until = None
        await db_session.commit()

    await wipe()
    yield
    await wipe()


async def _tracker(client, headers):
    made = await client.post("/api/profile/me/trackers", json={"label": "Phone"}, headers=headers)
    assert made.status_code in (200, 201), made.text
    return made.json()


async def _report(client, identifier, lat, lon, when=None):
    when = when or datetime.now(UTC)
    r = await client.get(
        "/api/v1/traccar",
        params={
            "id": identifier,
            "lat": str(lat),
            "lon": str(lon),
            "timestamp": int(when.timestamp()),
        },
    )
    assert r.status_code == 200


async def _me(client, headers, user_id):
    live = (await client.get("/api/tracking/live", headers=headers)).json()
    return next(p for p in live["people"] if p["driver"]["user_id"] == user_id)


@pytest.mark.asyncio
async def test_pause_drops_points_and_shows_paused(
    client, auth_headers, test_user, clean, db_session
):
    tracker = await _tracker(client, auth_headers)
    try:
        await _report(client, tracker["identifier"], 39.91234, -85.41234)
        paused = await client.post(
            "/api/privacy/me", json={"what": "pause", "minutes": 60}, headers=auth_headers
        )
        assert paused.status_code == 200, paused.text
        assert paused.json()["paused"] is True
        await _report(client, tracker["identifier"], 40.5, -86.5)
        count = len(
            (
                await db_session.scalars(
                    select(PersonPoint).where(PersonPoint.user_id == test_user["id"])
                )
            ).all()
        )
        assert count == 1
        me = await _me(client, auth_headers, test_user["id"])
        assert me["paused"] is True and me["approximate"] is True
        assert me["latitude"] == pytest.approx(39.92)

        resumed = await client.post(
            "/api/privacy/me", json={"what": "pause", "minutes": 0}, headers=auth_headers
        )
        assert resumed.json()["paused"] is False
    finally:
        await client.delete(
            f"/api/profile/me/trackers/{tracker['device_id']}", headers=auth_headers
        )


@pytest.mark.asyncio
async def test_area_only_rounds_points(client, auth_headers, test_user, clean, db_session):
    tracker = await _tracker(client, auth_headers)
    try:
        await client.post(
            "/api/privacy/me", json={"what": "area", "minutes": -1}, headers=auth_headers
        )
        await _report(client, tracker["identifier"], 39.91234, -85.41234)
        point = (
            await db_session.scalars(
                select(PersonPoint).where(PersonPoint.user_id == test_user["id"])
            )
        ).one()
        assert point.latitude == pytest.approx(39.92)
        assert point.longitude == pytest.approx(-85.42)
        state = (await client.get("/api/privacy/me", headers=auth_headers)).json()
        assert state["approximate"] is True and state["approx_until"] is None
    finally:
        await client.delete(
            f"/api/profile/me/trackers/{tracker['device_id']}", headers=auth_headers
        )


@pytest.mark.asyncio
async def test_family_can_turn_pausing_off(client, auth_headers, clean):
    settings = (await client.get("/api/safety/settings", headers=auth_headers)).json()
    assert settings["privacy_allow_pause"] is True
    off = await client.put(
        "/api/safety/settings",
        json={**settings, "privacy_allow_pause": False},
        headers=auth_headers,
    )
    assert off.json()["privacy_allow_pause"] is False
    try:
        refused = await client.post(
            "/api/privacy/me", json={"what": "pause", "minutes": 30}, headers=auth_headers
        )
        assert refused.status_code == 403
        # The website still sends only the first three; the rest stay as they were.
        again = await client.put(
            "/api/safety/settings",
            json={"speed_alert_kmh": 0, "notify_safety_alerts": True, "notify_low_battery": True},
            headers=auth_headers,
        )
        assert again.json()["privacy_allow_pause"] is False
    finally:
        await client.put(
            "/api/safety/settings",
            json={**settings, "privacy_allow_pause": True},
            headers=auth_headers,
        )


@pytest.mark.asyncio
async def test_who_looked(client, auth_headers, test_user, non_admin_user, clean, db_session):
    db_session.add(
        PersonPoint(
            user_id=non_admin_user["id"],
            latitude=39.9,
            longitude=-85.4,
            timestamp=datetime.now(UTC).replace(tzinfo=None),
            source="test",
        )
    )
    await db_session.commit()
    await client.get("/api/tracking/live", headers=auth_headers)
    await client.get("/api/tracking/live", headers=auth_headers)
    views = (
        await db_session.scalars(
            select(LocationView).where(LocationView.viewed_id == non_admin_user["id"])
        )
    ).all()
    assert len(views) == 1 and views[0].viewer_id == test_user["id"]

    login = await client.post(
        "/api/auth/login",
        json={"username": non_admin_user["username"], "password": "testpassword123"},
    )
    other = {
        "Authorization": f"Bearer {login.json()['access_token']}",
        "X-CSRF-Token": login.json()["csrf_token"],
    }
    seen = (await client.get("/api/privacy/views", headers=other)).json()
    assert [v["user_id"] for v in seen] == [test_user["id"]]


@pytest.mark.asyncio
async def test_guest_link(client, auth_headers, test_user, clean, db_session):
    db_session.add(
        PersonPoint(
            user_id=test_user["id"],
            latitude=39.91234,
            longitude=-85.41234,
            timestamp=datetime.now(UTC).replace(tzinfo=None),
            source="test",
        )
    )
    await db_session.commit()
    made = await client.post(
        "/api/privacy/links", json={"hours": 1, "label": "Mom"}, headers=auth_headers
    )
    assert made.status_code == 201, made.text
    path = made.json()["path"]
    token = path.rsplit("/", 1)[1]

    client.cookies.clear()
    seen = await client.get(f"/api/share/{token}")
    assert seen.status_code == 200, seen.text
    assert seen.json()["latitude"] == pytest.approx(39.91234)
    assert (await client.get("/api/share/not-a-real-token")).status_code == 404

    mine = (await client.get("/api/privacy/links", headers=auth_headers)).json()
    assert [link["label"] for link in mine] == ["Mom"]
    await client.delete(f"/api/privacy/links/{mine[0]['id']}", headers=auth_headers)
    assert (await client.get(f"/api/share/{token}")).status_code == 404


@pytest.mark.asyncio
async def test_arrival_rule_alerts_once(
    client, auth_headers, test_user, clean, db_session, monkeypatch
):
    from app.services import routine_service

    place = (
        await client.post(
            "/api/places",
            json={"name": "School", "latitude": 39.9, "longitude": -85.4, "radius_m": 150},
            headers=auth_headers,
        )
    ).json()
    now = datetime.now(UTC)
    local = now.astimezone(routine_service.household_zone())
    minute = local.hour * 60 + local.minute
    rule = await client.post(
        "/api/arrival-rules",
        json={
            "user_id": test_user["id"],
            "place_id": place["id"],
            "kind": "arrive_by",
            "days": "1111111",
            "minute": minute,
        },
        headers=auth_headers,
    )
    assert rule.status_code == 201, rule.text
    assert rule.json()["place_name"] == "School"

    sent = []
    monkeypatch.setattr(
        routine_service, "_dispatch_later", lambda db, kind, messages, label: sent.extend(messages)
    )
    assert await routine_service.check_arrival_rules(db_session, now=now) == 1
    assert "hasn't arrived at School" in sent[0][0]
    # Once a day.
    assert await routine_service.check_arrival_rules(db_session, now=now) == 0


@pytest.mark.asyncio
async def test_weather_warning_sent_once(client, test_user, clean, db_session, monkeypatch):
    from app.services import routine_service

    db_session.add(
        PersonPoint(
            user_id=test_user["id"],
            latitude=39.9,
            longitude=-85.4,
            timestamp=datetime.now(UTC).replace(tzinfo=None) - timedelta(minutes=5),
            source="test",
        )
    )
    await db_session.commit()

    async def fake_alerts(client, lat, lon):
        return [
            {
                "id": "urn:test:1",
                "event": "Tornado Warning",
                "severity": "Extreme",
                "messageType": "Alert",
                "headline": "Tornado Warning until 6:00 PM",
            },
            {
                "id": "urn:test:2",
                "event": "Wind Advisory",
                "severity": "Minor",
                "messageType": "Alert",
            },
        ]

    sent = []
    monkeypatch.setattr(routine_service, "_nws_alerts", fake_alerts)
    monkeypatch.setattr(
        routine_service, "_dispatch_later", lambda db, kind, messages, label: sent.extend(messages)
    )

    class Dummy:
        async def aclose(self):
            pass

    assert await routine_service.check_weather(db_session, client=Dummy()) == 1
    assert sent[0][0].startswith("Tornado Warning where")
    assert await routine_service.check_weather(db_session, client=Dummy()) == 0


def test_place_alert_schedule():
    from app.services.places_service import alert_on
    from app.utils.household_time import household_zone

    place = Place(
        name="School",
        latitude=0,
        longitude=0,
        alert_days="1111100",
        alert_start_min=420,
        alert_end_min=960,
    )
    zone = household_zone()
    monday_9 = datetime(2026, 12, 21, 9, 0, tzinfo=zone).astimezone(UTC).replace(tzinfo=None)
    monday_20 = datetime(2026, 12, 21, 20, 0, tzinfo=zone).astimezone(UTC).replace(tzinfo=None)
    saturday_9 = datetime(2026, 12, 26, 9, 0, tzinfo=zone).astimezone(UTC).replace(tzinfo=None)
    assert alert_on(place, monday_9)
    assert not alert_on(place, monday_20)
    assert not alert_on(place, saturday_9)
    assert alert_on(Place(name="Home", latitude=0, longitude=0), saturday_9)
