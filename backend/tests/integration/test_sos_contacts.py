"""Picking emergency contacts in the family: only they see your SOS."""

import pytest

from app.models.garagetracker import SafetyEvent
from app.models.user import User


@pytest.mark.asyncio
async def test_sos_only_reaches_picked_contacts(client, auth_headers, test_user, db_session):
    from tests._users import TEST_PASSWORD_HASH

    other = User(username="sos_other", email="sos_other@example.com", hashed_password=TEST_PASSWORD_HASH, is_active=True)
    db_session.add(other)
    await db_session.commit()
    try:
        # The other person sends an SOS.
        db_session.add(SafetyEvent(user_id=other.id, kind="sos", message="help"))
        await db_session.commit()
        seen = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert any(e["user_id"] == other.id and e["kind"] == "sos" for e in seen)

        # They pick someone else (only themselves here): now it's hidden from us.
        from app.models.garagetracker import SosContact

        db_session.add(SosContact(user_id=other.id, contact_user_id=other.id))
        await db_session.commit()
        seen = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert not any(e["user_id"] == other.id and e["kind"] == "sos" for e in seen)

        put = await client.put("/api/safety/sos-contacts", json={"user_ids": [other.id]}, headers=auth_headers)
        assert put.status_code == 200 and put.json()["user_ids"] == [other.id]
    finally:
        await db_session.delete(other)
        await db_session.commit()
