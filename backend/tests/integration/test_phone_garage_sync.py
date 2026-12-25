"""The iPhone app sends services and fill-ups logged on the phone to the
server for vehicles joined to a server vehicle (ios/GarageTracker/Core/GarageSync.swift).

These pin the exact shapes it sends, so a schema change can't quietly make
the phone's sync fail (it retries silently and the website never sees them).
"""

from __future__ import annotations

import pytest
from httpx import AsyncClient
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.vehicle import Vehicle


async def _vehicle(db_session: AsyncSession, user_id: int, vin: str) -> None:
    db_session.add(
        Vehicle(
            vin=vin,
            user_id=user_id,
            nickname="Phone sync",
            vehicle_type="Truck",
            year=2019,
            make="Ford",
            model="F-150",
        )
    )
    await db_session.commit()


@pytest.mark.integration
@pytest.mark.asyncio
class TestPhoneGarageSync:
    async def test_service_with_parts_and_labour(
        self, client: AsyncClient, auth_headers, test_user, db_session: AsyncSession
    ):
        vin = "1FTFW1E50KFA00042"
        await _vehicle(db_session, int(test_user["id"]), vin)
        body = {
            "date": "2026-11-21",
            "odometer_km": 138500.25,
            "notes": "0W-20 full synthetic\nShop: Main Street Auto",
            "service_category": "Maintenance",
            "line_items": [
                {
                    "description": "Full synthetic 5W-30",
                    "cost": 53.94,
                    "notes": "Qty 6 × $8.99",
                    "maintenance_type": "engine_oil_filter",
                    "category": "Maintenance",
                },
                {"description": "Labour", "cost": 35.0, "category": "Maintenance"},
            ],
        }
        resp = await client.post(
            f"/api/vehicles/{vin}/service-visits", json=body, headers=auth_headers
        )
        assert resp.status_code == 201, resp.text
        visit_id = resp.json()["id"]

        # An edit sends the visit fields only, without nulls.
        update = {"date": "2026-11-22", "odometer_km": 138600.0, "service_category": "Maintenance"}
        resp = await client.put(
            f"/api/vehicles/{vin}/service-visits/{visit_id}", json=update, headers=auth_headers
        )
        assert resp.status_code == 200, resp.text

        resp = await client.delete(
            f"/api/vehicles/{vin}/service-visits/{visit_id}", headers=auth_headers
        )
        assert resp.status_code == 204

    async def test_mod_with_just_a_cost(
        self, client: AsyncClient, auth_headers, test_user, db_session: AsyncSession
    ):
        vin = "1FTFW1E50KFA00043"
        await _vehicle(db_session, int(test_user["id"]), vin)
        body = {
            "date": "2026-06-01",
            "odometer_km": None,
            "notes": None,
            "service_category": "Upgrades",
            "line_items": [{"description": "Bed liner", "cost": 549.0, "category": "Upgrades"}],
        }
        resp = await client.post(
            f"/api/vehicles/{vin}/service-visits", json=body, headers=auth_headers
        )
        assert resp.status_code == 201, resp.text

    async def test_fill_up(
        self, client: AsyncClient, auth_headers, test_user, db_session: AsyncSession
    ):
        vin = "1FTFW1E50KFA00044"
        await _vehicle(db_session, int(test_user["id"]), vin)
        body = {
            "vin": vin,
            "date": "2026-12-20",
            "odometer_km": 158400.0,
            "liters": 79.123,
            "cost": 66.2,
            "is_full_tank": True,
            "notes": None,
            "station_name_freetext": "Speedway",
            "one_time_visit": True,
        }
        resp = await client.post(f"/api/vehicles/{vin}/fuel", json=body, headers=auth_headers)
        assert resp.status_code == 201, resp.text
        record_id = resp.json()["id"]

        update = {
            "date": "2026-12-21",
            "odometer_km": 158410.0,
            "liters": 79.2,
            "cost": 66.3,
            "is_full_tank": False,
            "station_name_freetext": "Shell",
        }
        resp = await client.put(
            f"/api/vehicles/{vin}/fuel/{record_id}", json=update, headers=auth_headers
        )
        assert resp.status_code == 200, resp.text

        resp = await client.delete(f"/api/vehicles/{vin}/fuel/{record_id}", headers=auth_headers)
        assert resp.status_code == 204
