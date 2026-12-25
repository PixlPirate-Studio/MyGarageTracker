"""Whose vehicle it is: set from the garage, shown on the garage data."""

import pytest


@pytest.mark.asyncio
async def test_set_and_clear_vehicle_person(client, auth_headers, test_user, test_vehicle):
    vin = test_vehicle["vin"]
    put = await client.put(f"/api/vehicles/{vin}/person", json={"user_id": test_user["id"]}, headers=auth_headers)
    assert put.status_code == 200, put.text
    assert put.json()["user_id"] == test_user["id"]
    dash = (await client.get("/api/dashboard", headers=auth_headers)).json()
    mine = next(v for v in dash["vehicles"] if v["vin"] == vin)
    assert mine["person_user_id"] == test_user["id"]
    cleared = await client.put(f"/api/vehicles/{vin}/person", json={"user_id": None}, headers=auth_headers)
    assert cleared.json()["user_id"] is None
