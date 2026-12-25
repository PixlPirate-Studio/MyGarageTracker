"""Group sharing levels, invite roles, pets, items, weekly report, flights, suggestions."""

from datetime import UTC, datetime, timedelta

import pytest
from sqlalchemy import delete

from app.models.garagetracker import (
    Circle,
    CircleMember,
    DriveSummary,
    PersonPoint,
    Pet,
    TrackedItem,
)


@pytest.fixture
async def clean(db_session, test_user, non_admin_user):
    ids = [test_user["id"], non_admin_user["id"]]

    async def wipe():
        await db_session.execute(delete(CircleMember))
        await db_session.execute(delete(Circle))
        await db_session.execute(delete(Pet))
        await db_session.execute(delete(TrackedItem))
        await db_session.execute(delete(DriveSummary))
        await db_session.execute(delete(PersonPoint).where(PersonPoint.user_id.in_(ids)))
        await db_session.commit()

    await wipe()
    yield
    await wipe()


@pytest.mark.asyncio
async def test_light_group_hides_history(
    client, auth_headers, test_user, non_admin_user, non_admin_headers, clean, db_session
):
    db_session.add(
        PersonPoint(
            user_id=test_user["id"],
            latitude=39.9,
            longitude=-85.4,
            timestamp=datetime.now(UTC).replace(tzinfo=None),
            source="test",
        )
    )
    await db_session.commit()
    group = await client.post(
        "/api/circles", json={"name": "Friends", "sharing": "light"}, headers=auth_headers
    )
    assert group.status_code == 200, group.text
    assert group.json()["sharing"] == "light"
    await client.post(
        f"/api/circles/{group.json()['id']}/members",
        json={"user_id": non_admin_user["id"]},
        headers=auth_headers,
    )
    other = non_admin_headers
    live = (await client.get("/api/tracking/live", headers=other)).json()
    assert any(p["driver"]["user_id"] == test_user["id"] for p in live["people"])
    day = datetime.now(UTC).date().isoformat()
    history = await client.get(
        f"/api/tracking/history?user_id={test_user['id']}&date={day}", headers=other
    )
    assert history.status_code == 403
    report = await client.get(f"/api/driving/report?user_id={test_user['id']}", headers=other)
    assert report.status_code == 403

    # Renaming keeps the sharing level; switching it to full opens history.
    renamed = await client.put(
        f"/api/circles/{group.json()['id']}", json={"name": "Pals"}, headers=auth_headers
    )
    assert renamed.json()["sharing"] == "light"
    await client.put(
        f"/api/circles/{group.json()['id']}",
        json={"name": "Pals", "sharing": "full"},
        headers=auth_headers,
    )
    other = non_admin_headers
    history = await client.get(
        f"/api/tracking/history?user_id={test_user['id']}&date={day}", headers=other
    )
    assert history.status_code == 200


@pytest.mark.asyncio
async def test_ended_group_no_longer_counts(client, auth_headers, clean):
    past = (datetime.now(UTC) - timedelta(hours=1)).isoformat()
    made = await client.post(
        "/api/circles", json={"name": "Road trip", "ends_at": past}, headers=auth_headers
    )
    assert made.status_code == 200
    mine = (await client.get("/api/circles", headers=auth_headers)).json()
    assert all(c["name"] != "Road trip" for c in mine)


@pytest.mark.asyncio
async def test_invite_with_role(client, auth_headers, db_session, clean):
    from app.models.user import User

    made = await client.post(
        "/api/app/invite",
        json={"name": "Grandma Test", "role": "grandparent"},
        headers=auth_headers,
    )
    assert made.status_code == 200, made.text
    uid = made.json()["user_id"]
    try:
        members = (await client.get("/api/app/members", headers=auth_headers)).json()
        assert next(m for m in members if m["user_id"] == uid)["role"] == "Grandparent"
        mom = await client.post(
            "/api/app/invite", json={"user_id": uid, "role": "mom"}, headers=auth_headers
        )
        assert mom.status_code == 200
        members = (await client.get("/api/app/members", headers=auth_headers)).json()
        assert next(m for m in members if m["user_id"] == uid)["role"] == "Mom"
    finally:
        from app.models.garagetracker import AppPairCode

        await db_session.execute(delete(AppPairCode).where(AppPairCode.user_id == uid))
        await db_session.execute(delete(User).where(User.id == uid))
        await db_session.commit()


@pytest.mark.asyncio
async def test_pet_lost_and_found(client, auth_headers, clean):
    pet = await client.post(
        "/api/pets",
        json={"name": "Max", "kind": "dog", "description": "Brown lab"},
        headers=auth_headers,
    )
    assert pet.status_code == 201, pet.text
    pid = pet.json()["id"]
    lost = await client.post(
        f"/api/pets/{pid}/lost", json={"latitude": 39.9, "longitude": -85.4}, headers=auth_headers
    )
    assert lost.json()["lost_since"] is not None
    found = await client.post(f"/api/pets/{pid}/found", headers=auth_headers)
    assert found.json()["lost_since"] is None
    assert [p["name"] for p in (await client.get("/api/pets", headers=auth_headers)).json()] == [
        "Max"
    ]


@pytest.mark.asyncio
async def test_item_with_tracker(client, auth_headers, clean, db_session):
    item = await client.post(
        "/api/items", json={"name": "Keys", "icon": "keys"}, headers=auth_headers
    )
    assert item.status_code == 201
    iid = item.json()["id"]
    marked = await client.post(
        f"/api/items/{iid}/here", json={"latitude": 39.9, "longitude": -85.4}, headers=auth_headers
    )
    assert marked.json()["latitude"] == 39.9
    tracker = await client.post(f"/api/items/{iid}/tracker", headers=auth_headers)
    assert tracker.status_code == 200, tracker.text
    ident = tracker.json()["identifier"]
    r = await client.get(
        "/api/v1/traccar",
        params={
            "id": ident,
            "lat": "40.1",
            "lon": "-86.2",
            "timestamp": int(datetime.now(UTC).timestamp()),
            "batt": "77",
        },
    )
    assert r.status_code == 200
    items = (await client.get("/api/items", headers=auth_headers)).json()
    assert items[0]["latitude"] == pytest.approx(40.1)
    assert items[0]["has_tracker"] is True and items[0]["battery_pct"] == 77
    await client.delete(f"/api/items/{iid}", headers=auth_headers)


@pytest.mark.asyncio
async def test_family_week(client, auth_headers, test_user, clean):
    now = datetime.now(UTC)
    r = await client.post(
        "/api/driving/trips",
        json={
            "client_id": "w1",
            "started_at": (now - timedelta(minutes=30)).isoformat(),
            "ended_at": now.isoformat(),
            "distance_km": 20,
            "max_speed_kmh": 110,
            "hard_brakes": 1,
            "rapid_accels": 0,
            "speeding_seconds": 0,
            "phone_seconds": 0,
            "score": 95,
        },
        headers=auth_headers,
    )
    assert r.status_code == 200, r.text
    week = (await client.get("/api/driving/family", headers=auth_headers)).json()
    me = next(p for p in week["people"] if p["user_id"] == test_user["id"])
    assert me["drives"] == 1 and week["top_speed_user_id"] == test_user["id"]


@pytest.mark.asyncio
async def test_flight_landing_alert(client, auth_headers, test_user, clean, monkeypatch):
    sent = []
    import app.services.post_commit as post_commit

    original = post_commit.after_commit

    def capture(db, job, label=""):
        if "flight" in label:
            sent.append(label)
        return original(db, job, label=label)

    monkeypatch.setattr(post_commit, "after_commit", capture)
    tracker = (
        await client.post("/api/profile/me/trackers", json={"label": "Phone"}, headers=auth_headers)
    ).json()
    try:
        start = datetime.now(UTC) - timedelta(hours=3)
        for lat, lon, when in ((39.77, -86.16, start), (33.64, -84.43, start + timedelta(hours=2))):
            await client.get(
                "/api/v1/traccar",
                params={
                    "id": tracker["identifier"],
                    "lat": str(lat),
                    "lon": str(lon),
                    "timestamp": int(when.timestamp()),
                },
            )
        assert sent
    finally:
        await client.delete(
            f"/api/profile/me/trackers/{tracker['device_id']}", headers=auth_headers
        )


@pytest.mark.asyncio
async def test_place_suggestions(client, auth_headers, test_user, clean, db_session):
    base = datetime.now(UTC).replace(tzinfo=None) - timedelta(days=5)
    for day in range(4):
        for minute in range(3):
            db_session.add(
                PersonPoint(
                    user_id=test_user["id"],
                    latitude=39.9101,
                    longitude=-85.4101,
                    timestamp=base + timedelta(days=day, minutes=minute),
                    speed_kmh=0,
                    source="test",
                )
            )
    await db_session.commit()
    found = (await client.get("/api/places/suggestions", headers=auth_headers)).json()
    assert found and found[0]["days"] == 4


@pytest.mark.asyncio
async def test_ring_phone(client, auth_headers, test_user, non_admin_user, clean, db_session):
    from app.models.garagetracker import SafetyEvent

    rang = await client.post(
        "/api/safety/ring", json={"user_id": non_admin_user["id"]}, headers=auth_headers
    )
    assert rang.status_code == 200, rang.text
    assert rang.json()["kind"] == "ring"
    assert rang.json()["message"].startswith(f"@{non_admin_user['id']} ")
    assert (
        await client.post(
            "/api/safety/ring", json={"user_id": test_user["id"]}, headers=auth_headers
        )
    ).status_code == 404
    await db_session.execute(delete(SafetyEvent))
    await db_session.commit()


@pytest.mark.asyncio
async def test_pet_details_and_routine(client, auth_headers, clean, db_session, monkeypatch):
    from app.models.garagetracker import PetRoutine
    from app.services import routine_service

    pet = (
        await client.post(
            "/api/pets",
            json={
                "name": "Teddy",
                "kind": "dog",
                "breed": "Husky",
                "color": "Gray",
                "weight_kg": 25,
                "sex": "male",
            },
            headers=auth_headers,
        )
    ).json()
    assert pet["breed"] == "Husky" and pet["sex"] == "male"
    now = datetime.now(UTC)
    local = now.astimezone(routine_service.household_zone())
    made = await client.post(
        f"/api/pets/{pet['id']}/routines",
        json={"title": "Morning walk", "minute": local.hour * 60 + local.minute},
        headers=auth_headers,
    )
    assert made.status_code == 201, made.text
    sent = []
    monkeypatch.setattr(
        routine_service, "_dispatch_later", lambda db, kind, messages, label: sent.extend(messages)
    )
    assert await routine_service.send_pet_routines(db_session, now=now) == 1
    assert sent[0][0] == "Teddy: Morning walk"
    assert await routine_service.send_pet_routines(db_session, now=now) == 0
    await db_session.execute(delete(PetRoutine))
    await db_session.commit()


@pytest.mark.asyncio
async def test_nudges(
    client, auth_headers, non_admin_user, non_admin_headers, test_user, clean, db_session
):
    from app.models.garagetracker import Nudge

    sent = await client.post(
        "/api/nudges",
        json={"to_user_id": non_admin_user["id"], "kind": "love"},
        headers=auth_headers,
    )
    assert sent.status_code == 201, sent.text
    bad = await client.post(
        "/api/nudges",
        json={"to_user_id": non_admin_user["id"], "kind": "hello there"},
        headers=auth_headers,
    )
    assert bad.status_code == 422
    inbox = (await client.get("/api/nudges/inbox", headers=non_admin_headers)).json()
    assert [n["kind"] for n in inbox] == ["love"] and inbox[0]["from_user_id"] == test_user["id"]
    await client.post("/api/nudges/seen", headers=non_admin_headers)
    assert (await client.get("/api/nudges/inbox", headers=non_admin_headers)).json() == []
    await db_session.execute(delete(Nudge))
    await db_session.commit()
