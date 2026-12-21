"""Phone trackers (Traccar / OsmAnd protocol) end to end, plus the live map API.

GarageTracker addition. Each test seeds its own vehicle and device under a
uuid suffix and cleans up, like test_torque_sim_drive.py.
"""

import json
import uuid
from datetime import UTC, datetime

import pytest
import pytest_asyncio
from sqlalchemy import delete, select

from app.models.livelink_device import LiveLinkDevice
from app.models.location_point import LocationPoint
from app.models.vehicle import Vehicle
from app.models.vehicle_telemetry import VehicleTelemetry
from app.routes.traccar import redact_traccar_identifier
from app.services.livelink_sources.traccar import parse_json_body, parse_query
from app.services.traccar_service import TraccarService, generate_identifier

pytestmark = pytest.mark.usefixtures("livelink_enabled")


# ---------------------------------------------------------------------------
# Parser (pure)
# ---------------------------------------------------------------------------


def test_query_string_is_parsed_and_knots_become_kmh():
    pos = parse_query(
        {
            "id": "mgt-abc",
            "lat": "39.7684",
            "lon": "-86.1581",
            "timestamp": "1764374400",
            "speed": "10",
            "bearing": "90",
            "altitude": "220",
            "batt": "87",
            "fuel": "62",
        }
    )
    assert pos is not None
    assert pos.identifier == "mgt-abc"
    assert pos.latitude == pytest.approx(39.7684)
    assert pos.speed_kmh == pytest.approx(18.52)
    assert pos.heading == 90
    assert pos.phone_battery_pct == 87
    assert pos.extras == {"fuel": 62.0}
    assert pos.timestamp == datetime(2025, 11, 29, tzinfo=UTC).replace(tzinfo=None)


def test_json_body_is_parsed_and_ms_become_kmh():
    pos = parse_json_body(
        {
            "device_id": "mgt-abc",
            "location": {
                "timestamp": "2026-11-28T22:00:00Z",
                "coords": {"latitude": 39.5, "longitude": -86.1, "speed": 10, "heading": -1},
                "battery": {"level": 0.42, "is_charging": False},
            },
        }
    )
    assert pos is not None
    assert pos.speed_kmh == pytest.approx(36.0)
    assert pos.heading is None
    assert pos.phone_battery_pct == 42.0


@pytest.mark.parametrize(
    "params",
    [
        {"lat": "39", "lon": "-86"},  # no id
        {"id": "x", "lat": "200", "lon": "-86"},  # out of range
        {"id": "x", "lat": "0", "lon": "0"},  # null island, no fix
        {"id": "x", "lat": "abc", "lon": "-86"},
    ],
)
def test_bad_reports_are_ignored(params):
    assert parse_query(params) is None


def test_identifier_is_redacted_from_logs():
    line = '"GET /api/v1/traccar?lat=1&id=mgt-secret123&lon=2 HTTP/1.1" 200'
    out = redact_traccar_identifier(line)
    assert "mgt-secret123" not in out
    assert "id=<redacted>" in out


def test_identifiers_are_unique_and_unambiguous():
    ids = {generate_identifier() for _ in range(200)}
    assert len(ids) == 200
    assert not any(ch in "01lo" for i in ids for ch in i[4:])


# ---------------------------------------------------------------------------
# Route
# ---------------------------------------------------------------------------


@pytest_asyncio.fixture
async def phone_tracker(db_session, test_user):
    from app.models.garagetracker import PersonPlaceEvent, PersonPoint, PersonPresence

    suffix = uuid.uuid4().hex[:10]
    vin = f"TCSIM{suffix.upper()}XX"[:17]
    db_session.add(
        Vehicle(vin=vin, user_id=test_user["id"], nickname="Phone sim", vehicle_type="Truck")
    )
    await db_session.flush()
    device, identifier = await TraccarService(db_session).create_source(vin, "Test phone")
    await db_session.commit()
    yield identifier, vin, device.device_id
    for model in (VehicleTelemetry, LocationPoint):
        await db_session.execute(delete(model).where(model.vin == vin))
    for person_model in (PersonPoint, PersonPresence, PersonPlaceEvent):
        await db_session.execute(
            delete(person_model).where(person_model.user_id == test_user["id"])
        )
    await db_session.execute(delete(LiveLinkDevice).where(LiveLinkDevice.vin == vin))
    await db_session.execute(delete(Vehicle).where(Vehicle.vin == vin))
    await db_session.commit()


@pytest.mark.asyncio
async def test_osmand_get_records_a_point_and_telemetry(client, db_session, phone_tracker):
    identifier, vin, _ = phone_tracker
    resp = await client.get(
        "/api/v1/traccar",
        params={
            "id": identifier,
            "lat": "39.61",
            "lon": "-86.10",
            "speed": "20",
            "batt": "55",
            "fuel": "70",
        },
    )
    assert resp.status_code == 200

    point = (
        await db_session.execute(select(LocationPoint).where(LocationPoint.vin == vin))
    ).scalar_one()
    assert point.source == "traccar"
    assert float(point.latitude) == pytest.approx(39.61)
    assert float(point.speed) == pytest.approx(37.04, abs=0.01)

    keys = {
        t.param_key
        for t in (
            await db_session.execute(select(VehicleTelemetry).where(VehicleTelemetry.vin == vin))
        ).scalars()
    }
    assert {"PHONE_BATTERY", "FUEL_LEVEL"} <= keys


@pytest.mark.asyncio
async def test_json_post_records_a_point(client, db_session, phone_tracker):
    identifier, vin, _ = phone_tracker
    body = {
        "device_id": identifier,
        "location": {"coords": {"latitude": 39.62, "longitude": -86.11, "speed": 5}},
    }
    resp = await client.post(
        "/api/v1/traccar", content=json.dumps(body), headers={"Content-Type": "application/json"}
    )
    assert resp.status_code == 200
    points = (
        (await db_session.execute(select(LocationPoint).where(LocationPoint.vin == vin)))
        .scalars()
        .all()
    )
    assert len(points) == 1


@pytest.mark.asyncio
async def test_unknown_identifier_is_refused(client):
    resp = await client.get("/api/v1/traccar", params={"id": "mgt-nope", "lat": "39", "lon": "-86"})
    assert resp.status_code == 403


@pytest.mark.asyncio
async def test_live_endpoint_returns_latest_position(client, auth_headers, phone_tracker):
    identifier, vin, _ = phone_tracker
    await client.get("/api/v1/traccar", params={"id": identifier, "lat": "39.70", "lon": "-86.20"})
    resp = await client.get("/api/tracking/live", headers=auth_headers)
    assert resp.status_code == 200
    mine = [p for p in resp.json()["positions"] if p["vin"] == vin]
    assert len(mine) == 1
    assert mine[0]["nickname"] == "Phone sim"
    assert mine[0]["latitude"] == pytest.approx(39.70)


@pytest.mark.asyncio
async def test_phone_tracker_crud(client, auth_headers, phone_tracker):
    _, vin, _ = phone_tracker
    created = await client.post(
        f"/api/vehicles/{vin}/phone-trackers", json={"label": "Her iPhone"}, headers=auth_headers
    )
    assert created.status_code == 200
    data = created.json()
    assert data["identifier"].startswith("mgt-")
    assert data["server_url"].endswith("/api/v1/traccar")

    listed = await client.get(f"/api/vehicles/{vin}/phone-trackers", headers=auth_headers)
    assert listed.status_code == 200
    assert any(t["device_id"] == data["device_id"] for t in listed.json()["trackers"])
    assert "identifier" not in json.dumps(listed.json()["trackers"])

    removed = await client.delete(
        f"/api/vehicles/{vin}/phone-trackers/{data['device_id']}", headers=auth_headers
    )
    assert removed.status_code == 204


# ---------------------------------------------------------------------------
# Driver profiles (photo, map marker) and drivers on the live map
# ---------------------------------------------------------------------------


def _png_bytes() -> bytes:
    import io

    from PIL import Image

    buf = io.BytesIO()
    Image.new("RGB", (640, 480), (200, 40, 40)).save(buf, format="PNG")
    return buf.getvalue()


@pytest.mark.asyncio
async def test_marker_choice_round_trips(client, auth_headers):
    resp = await client.put(
        "/api/profile/me/marker",
        json={"marker_style": "icon", "marker_icon": "truck", "marker_color": "#EA580C"},
        headers=auth_headers,
    )
    assert resp.status_code == 200
    body = resp.json()
    assert (body["marker_style"], body["marker_icon"], body["marker_color"]) == (
        "icon",
        "truck",
        "#ea580c",
    )
    bad = await client.put(
        "/api/profile/me/marker", json={"marker_style": "rocket"}, headers=auth_headers
    )
    assert bad.status_code == 422


@pytest.mark.asyncio
async def test_driver_photo_upload_serve_and_remove(client, auth_headers):
    resp = await client.post(
        "/api/profile/me/avatar",
        files={"file": ("me.png", _png_bytes(), "image/png")},
        headers=auth_headers,
    )
    assert resp.status_code == 200, resp.text
    url = resp.json()["avatar_url"]
    assert url and url.startswith("/api/profile/avatars/")

    image = await client.get(url, headers=auth_headers)
    assert image.status_code == 200
    assert image.headers["content-type"] == "image/jpeg"

    junk = await client.post(
        "/api/profile/me/avatar",
        files={"file": ("x.png", b"not a photo", "image/png")},
        headers=auth_headers,
    )
    assert junk.status_code == 400

    removed = await client.delete("/api/profile/me/avatar", headers=auth_headers)
    assert removed.status_code == 200
    assert removed.json()["avatar_url"] is None


@pytest.mark.asyncio
async def test_tracker_driver_shows_on_the_live_map(client, auth_headers, test_user, phone_tracker):
    _, vin, _ = phone_tracker
    created = await client.post(
        f"/api/vehicles/{vin}/phone-trackers", json={"label": "Mine"}, headers=auth_headers
    )
    data = created.json()
    listed = await client.get(f"/api/vehicles/{vin}/phone-trackers", headers=auth_headers)
    mine = next(t for t in listed.json()["trackers"] if t["device_id"] == data["device_id"])
    assert mine["driver_user_id"] == test_user["id"]

    await client.get(
        "/api/v1/traccar", params={"id": data["identifier"], "lat": "39.71", "lon": "-86.21"}
    )
    live = (await client.get("/api/tracking/live", headers=auth_headers)).json()
    assert live["drivers"][vin]["user_id"] == test_user["id"]
    position = next(p for p in live["positions"] if p["vin"] == vin)
    assert position["driver"]["user_id"] == test_user["id"]

    cleared = await client.patch(
        f"/api/vehicles/{vin}/phone-trackers/{data['device_id']}",
        json={"driver_user_id": None},
        headers=auth_headers,
    )
    assert cleared.status_code == 204


@pytest.mark.asyncio
async def test_people_lists_active_accounts(client, auth_headers, test_user):
    resp = await client.get("/api/profile/people", headers=auth_headers)
    assert resp.status_code == 200
    assert any(p["user_id"] == test_user["id"] for p in resp.json()["people"])


# ---------------------------------------------------------------------------
# Places (arrive/leave), timeline, battery on the map
# ---------------------------------------------------------------------------


@pytest_asyncio.fixture
async def home_place(client, auth_headers, db_session):
    from app.models.garagetracker import Place, PlaceEvent, PlacePresence

    resp = await client.post(
        "/api/places",
        json={"name": "Home", "latitude": 39.5, "longitude": -86.1, "radius_m": 150},
        headers=auth_headers,
    )
    assert resp.status_code == 201, resp.text
    place = resp.json()
    yield place
    for model in (PlaceEvent, PlacePresence):
        await db_session.execute(delete(model).where(model.place_id == place["id"]))
    await db_session.execute(delete(Place).where(Place.id == place["id"]))
    await db_session.commit()


@pytest.mark.asyncio
async def test_arriving_and_leaving_a_place(client, auth_headers, phone_tracker, home_place):
    identifier, vin, _ = phone_tracker
    base = 1764374400

    async def ping(lat, lon, offset, **extra):
        r = await client.get(
            "/api/v1/traccar",
            params={"id": identifier, "lat": lat, "lon": lon, "timestamp": base + offset, **extra},
        )
        assert r.status_code == 200

    await ping("39.52", "-86.10", 0)  # 2 km away: first sighting, no event
    await ping("39.5005", "-86.1", 60, batt="64")  # inside: arrived
    live = (await client.get("/api/tracking/live", headers=auth_headers)).json()
    mine = next(p for p in live["positions"] if p["vin"] == vin)
    assert mine["at_place"] == "Home"
    assert mine["phone_battery_pct"] == 64

    await ping("39.5014", "-86.1", 120)  # 156 m: inside the leave margin, still home
    await ping("39.52", "-86.10", 180)  # gone: left

    events = (await client.get("/api/places/events", headers=auth_headers)).json()
    mine = [(e["kind"], e["place_name"]) for e in events if e["vin"] == vin]
    assert mine == [("left", "Home"), ("arrived", "Home")]

    places = (await client.get("/api/places", headers=auth_headers)).json()
    assert vin not in next(p for p in places if p["id"] == home_place["id"])["vehicles_inside"]


@pytest.mark.asyncio
async def test_timeline_for_a_day(client, auth_headers, phone_tracker, home_place):
    identifier, vin, _ = phone_tracker
    base = 1764374400  # 2025-11-29 00:00 UTC
    # Drive in, then sit at home for ten minutes.
    route = [("39.52", "-86.10", 0), ("39.51", "-86.10", 120), ("39.5003", "-86.1", 240)]
    route += [("39.5003", "-86.1", 240 + 60 * k) for k in range(1, 11)]
    for lat, lon, offset in route:
        await client.get(
            "/api/v1/traccar",
            params={
                "id": identifier,
                "lat": lat,
                "lon": lon,
                "timestamp": base + offset,
                "speed": "20",
            },
        )
    resp = await client.get(
        "/api/tracking/history",
        params={"vin": vin, "date": "2025-11-29", "tz_offset_minutes": 0},
        headers=auth_headers,
    )
    assert resp.status_code == 200, resp.text
    day = resp.json()
    assert len(day["points"]) == len(route)
    assert day["distance_km"] > 1.5
    assert any(s["place_name"] == "Home" for s in day["stops"])
    assert [e["kind"] for e in day["events"]] == ["arrived"]


@pytest.mark.asyncio
async def test_place_validation_and_delete(client, auth_headers):
    bad = await client.post(
        "/api/places", json={"name": "", "latitude": 99, "longitude": 0}, headers=auth_headers
    )
    assert bad.status_code == 422
    made = await client.post(
        "/api/places",
        json={"name": "Work", "latitude": 39.7, "longitude": -86.2},
        headers=auth_headers,
    )
    pid = made.json()["id"]
    updated = await client.put(
        f"/api/places/{pid}",
        json={
            "name": "Work",
            "latitude": 39.7,
            "longitude": -86.2,
            "radius_m": 300,
            "notify": False,
        },
        headers=auth_headers,
    )
    assert updated.json()["radius_m"] == 300
    assert (await client.delete(f"/api/places/{pid}", headers=auth_headers)).status_code == 204


# ---------------------------------------------------------------------------
# People (Life360-style): personal phones, person history, vehicle follow mode
# ---------------------------------------------------------------------------


@pytest_asyncio.fixture
async def my_phone(client, auth_headers, db_session, test_user):
    from app.models.garagetracker import (
        PersonPlaceEvent,
        PersonPoint,
        PersonPresence,
        PhoneTrackerDriver,
    )

    made = await client.post(
        "/api/profile/me/trackers", json={"label": "My iPhone"}, headers=auth_headers
    )
    assert made.status_code == 200, made.text
    yield made.json()
    for model in (PersonPoint, PersonPresence, PersonPlaceEvent):
        await db_session.execute(delete(model).where(model.user_id == test_user["id"]))
    await db_session.execute(
        delete(PhoneTrackerDriver).where(PhoneTrackerDriver.device_id == made.json()["device_id"])
    )
    await db_session.execute(
        delete(LiveLinkDevice).where(LiveLinkDevice.device_id == made.json()["device_id"])
    )
    await db_session.commit()


@pytest.mark.asyncio
async def test_personal_phone_shows_me_on_the_map(client, auth_headers, test_user, my_phone):
    base = int(datetime.now(UTC).timestamp()) - 120
    for offset, lat in ((0, "39.60"), (60, "39.61")):
        r = await client.get(
            "/api/v1/traccar",
            params={
                "id": my_phone["identifier"],
                "lat": lat,
                "lon": "-86.1",
                "timestamp": base + offset,
                "batt": "51",
            },
        )
        assert r.status_code == 200
    live = (await client.get("/api/tracking/live", headers=auth_headers)).json()
    me = next(p for p in live["people"] if p["driver"]["user_id"] == test_user["id"])
    assert me["latitude"] == pytest.approx(39.61)
    assert me["battery_pct"] == 51
    assert me["in_vin"] is None

    today = datetime.fromtimestamp(base, tz=UTC).date().isoformat()
    day = await client.get(
        "/api/tracking/history",
        params={"user_id": test_user["id"], "date": today},
        headers=auth_headers,
    )
    assert day.status_code == 200, day.text
    assert len(day.json()["points"]) >= 2

    mine = await client.get("/api/profile/me/trackers", headers=auth_headers)
    assert any(t["device_id"] == my_phone["device_id"] and t["vin"] is None for t in mine.json())


@pytest.mark.asyncio
async def test_person_arrives_home(client, auth_headers, test_user, my_phone, home_place):
    base = int(datetime.now(UTC).timestamp()) - 120
    for offset, lat in ((0, "39.52"), (60, "39.5004")):
        await client.get(
            "/api/v1/traccar",
            params={
                "id": my_phone["identifier"],
                "lat": lat,
                "lon": "-86.1",
                "timestamp": base + offset,
            },
        )
    events = (await client.get("/api/places/events", headers=auth_headers)).json()
    assert any(e["user_id"] == test_user["id"] and e["kind"] == "arrived" for e in events)
    live = (await client.get("/api/tracking/live", headers=auth_headers)).json()
    me = next(p for p in live["people"] if p["driver"]["user_id"] == test_user["id"])
    assert me["at_place"] == "Home"


@pytest.mark.asyncio
async def test_vehicle_follows_only_while_driving(
    client, auth_headers, db_session, test_user, phone_tracker
):
    _, vin, _ = phone_tracker
    made = (
        await client.post(f"/api/vehicles/{vin}/phone-trackers", json={}, headers=auth_headers)
    ).json()
    patched = await client.patch(
        f"/api/vehicles/{vin}/phone-trackers/{made['device_id']}",
        json={"driver_user_id": test_user["id"], "vehicle_mode": "driving"},
        headers=auth_headers,
    )
    assert patched.status_code == 204
    base = 1764374400

    async def ping(offset, knots):
        await client.get(
            "/api/v1/traccar",
            params={
                "id": made["identifier"],
                "lat": "39.6",
                "lon": f"{-86.1 + offset / 100000:.5f}",
                "timestamp": base + offset,
                "speed": knots,
            },
        )

    async def vehicle_points():
        return len(
            (await db_session.execute(select(LocationPoint).where(LocationPoint.vin == vin)))
            .scalars()
            .all()
        )

    await ping(0, "2")  # walking: person only
    assert await vehicle_points() == 0
    await ping(60, "25")  # driving: the vehicle too
    assert await vehicle_points() == 1
    await ping(120, "0")  # stopped right after: still the vehicle (tail)
    assert await vehicle_points() == 2
    await ping(600, "2")  # walking away later: person only
    assert await vehicle_points() == 2

    listed = (await client.get(f"/api/vehicles/{vin}/phone-trackers", headers=auth_headers)).json()
    assert (
        next(t for t in listed["trackers"] if t["device_id"] == made["device_id"])["vehicle_mode"]
        == "driving"
    )

    from app.models.garagetracker import PersonPoint

    await db_session.execute(delete(PersonPoint).where(PersonPoint.user_id == test_user["id"]))
    await db_session.commit()


@pytest.mark.asyncio
async def test_sharing_toggle(client, auth_headers):
    off = await client.put(
        "/api/profile/me/sharing", json={"share_location": False}, headers=auth_headers
    )
    assert off.status_code == 200 and off.json()["share_location"] is False
    on = await client.put(
        "/api/profile/me/sharing", json={"share_location": True}, headers=auth_headers
    )
    assert on.json()["share_location"] is True


@pytest.mark.asyncio
async def test_tile_shows_the_owner_before_anyone_drives(
    client, auth_headers, test_user, phone_tracker
):
    """A vehicle nobody has driven yet still shows a driver circle: its owner."""
    _, vin, _ = phone_tracker
    live = (await client.get("/api/tracking/live", headers=auth_headers)).json()
    assert live["drivers"][vin]["user_id"] == test_user["id"]
    assert live["drivers"][vin]["seen_at"] is None


@pytest.mark.asyncio
async def test_display_name_changes_without_touching_the_login(
    client, auth_headers, test_user, db_session
):
    """Your shown name changes everywhere; your username (login) does not."""
    from app.models.user import User

    before = await db_session.get(User, test_user["id"])
    login = before.username
    resp = await client.put(
        "/api/profile/me/name", json={"display_name": "  Big   Dave "}, headers=auth_headers
    )
    assert resp.status_code == 200
    body = resp.json()
    assert body["name"] == "Big Dave"
    assert body["display_name"] == "Big Dave"
    people = (await client.get("/api/profile/people", headers=auth_headers)).json()["people"]
    assert any(p["name"] == "Big Dave" for p in people)
    await db_session.refresh(before)
    assert before.username == login

    cleared = await client.put(
        "/api/profile/me/name", json={"display_name": ""}, headers=auth_headers
    )
    assert cleared.json()["display_name"] is None
    assert cleared.json()["name"] == cleared.json()["account_name"]


@pytest.mark.asyncio
async def test_my_phone_can_also_move_a_vehicle_while_driving(
    client, auth_headers, db_session, test_user, phone_tracker
):
    """The app's own tracker shows you, and follows your vehicle only while driving."""
    from app.models.garagetracker import PhoneTrackerDriver

    _, vin, _ = phone_tracker
    made = await client.post(
        "/api/profile/me/trackers", json={"label": "Jared's iPhone"}, headers=auth_headers
    )
    device_id = made.json()["device_id"]
    linked = await client.put(
        f"/api/profile/me/trackers/{device_id}/vehicle", json={"vin": vin}, headers=auth_headers
    )
    assert linked.status_code == 200, linked.text
    assert linked.json()["vin"] == vin
    link = await db_session.get(PhoneTrackerDriver, device_id)
    await db_session.refresh(link)
    assert link.vehicle_mode == "driving"

    cleared = await client.put(
        f"/api/profile/me/trackers/{device_id}/vehicle", json={"vin": None}, headers=auth_headers
    )
    assert cleared.json()["vin"] is None
    await client.delete(f"/api/profile/me/trackers/{device_id}", headers=auth_headers)


@pytest.mark.asyncio
async def test_own_map_icon_keeps_transparency_and_shows_to_others(
    client, auth_headers, test_user, phone_tracker
):
    """Upload a map icon separate from the photo; everyone's map gets it."""
    import io

    from PIL import Image

    picture = io.BytesIO()
    Image.new("RGBA", (600, 300), (255, 0, 0, 0)).save(picture, format="PNG")
    resp = await client.post(
        "/api/profile/me/marker-image",
        files={"file": ("icon.png", picture.getvalue(), "image/png")},
        headers=auth_headers,
    )
    assert resp.status_code == 200, resp.text
    body = resp.json()
    assert body["marker_style"] == "custom"
    assert body["marker_image_url"].startswith(f"/api/profile/marker-images/{test_user['id']}")

    image = await client.get(body["marker_image_url"], headers=auth_headers)
    assert image.status_code == 200
    with Image.open(io.BytesIO(image.content)) as saved:
        assert saved.mode == "RGBA"
        assert max(saved.size) <= 256

    _, vin, _ = phone_tracker
    live = (await client.get("/api/tracking/live", headers=auth_headers)).json()
    assert live["drivers"][vin]["marker_image_url"] == body["marker_image_url"]

    gone = await client.delete("/api/profile/me/marker-image", headers=auth_headers)
    assert gone.json()["marker_image_url"] is None
    assert gone.json()["marker_style"] != "custom"
