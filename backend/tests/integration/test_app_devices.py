"""The GarageTracker phone app: info, password sign-in, QR pairing, sessions."""

import pytest
from sqlalchemy import delete

from app.models.garagetracker import AppDevice, AppPairCode


@pytest.fixture
async def clean_devices(db_session, test_user):
    await db_session.execute(delete(AppDevice).where(AppDevice.user_id == test_user["id"]))
    await db_session.execute(delete(AppPairCode).where(AppPairCode.user_id == test_user["id"]))
    await db_session.commit()
    yield
    await db_session.execute(delete(AppDevice).where(AppDevice.user_id == test_user["id"]))
    await db_session.commit()


@pytest.mark.asyncio
async def test_info_says_this_is_garagetracker(client):
    body = (await client.get("/api/app/info")).json()
    assert body["app"] == "GarageTracker"
    assert body["api_version"] == 1
    assert body["auth_mode"] == "local"


@pytest.mark.asyncio
async def test_password_sign_in_then_session_then_api(client, test_user, clean_devices):
    bad = await client.post(
        "/api/app/login", json={"username": test_user["username"], "password": "nope"}
    )
    assert bad.status_code == 401

    signed = await client.post(
        "/api/app/login",
        json={
            "username": test_user["username"],
            "password": "testpassword123",
            "device_name": "Jared's iPhone",
        },
    )
    assert signed.status_code == 200, signed.text
    body = signed.json()
    key = body["device_key"]
    assert key.startswith("gtapp_")

    client.cookies.clear()
    fresh = await client.post("/api/app/session", json={"device_key": key})
    assert fresh.status_code == 200
    session = fresh.json()
    headers = {
        "Authorization": f"Bearer {session['access_token']}",
        "X-CSRF-Token": session["csrf_token"],
    }
    # The session works for normal API calls, writes included.
    me = await client.get("/api/profile/me", headers=headers)
    assert me.status_code == 200
    sharing = await client.put(
        "/api/profile/me/sharing", json={"share_location": True}, headers=headers
    )
    assert sharing.status_code == 200

    devices = (await client.get("/api/app/devices", headers=headers)).json()
    assert [d["name"] for d in devices] == ["Jared's iPhone"]

    # Signing the phone out stops its key working.
    gone = await client.delete(f"/api/app/devices/{body['device_id']}", headers=headers)
    assert gone.status_code == 204
    again = await client.post("/api/app/session", json={"device_key": key})
    assert again.status_code == 401


@pytest.mark.asyncio
async def test_qr_pairing_code_works_once(client, test_user, clean_devices):
    login = await client.post(
        "/api/auth/login",
        json={"username": test_user["username"], "password": "testpassword123"},
    )
    web = {
        "Authorization": f"Bearer {login.json()['access_token']}",
        "X-CSRF-Token": login.json()["csrf_token"],
    }
    made = await client.post("/api/app/codes", headers=web)
    assert made.status_code == 200
    code = made.json()["code"]
    assert len(code) == 8

    client.cookies.clear()
    paired = await client.post("/api/app/pair", json={"code": code.lower(), "device_name": "iPad"})
    assert paired.status_code == 200, paired.text
    assert paired.json()["session"]["user_id"] == test_user["id"]

    reused = await client.post("/api/app/pair", json={"code": code})
    assert reused.status_code == 401
