"""Phone trackers (Traccar / OsmAnd protocol) end to end, plus the live map API.

My Garage Tracker addition. Each test seeds its own vehicle and device under a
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
    await db_session.execute(
        delete(LiveLinkDevice).where(LiveLinkDevice.device_id == device.device_id)
    )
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
