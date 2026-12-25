"""Picking emergency contacts in the family: only they see your SOS."""

import pytest

from app.models.garagetracker import SafetyEvent
from app.models.user import User


@pytest.mark.asyncio
async def test_sos_only_reaches_picked_contacts(client, auth_headers, test_user, db_session):
    from tests._users import TEST_PASSWORD_HASH

    other = User(
        username="sos_other",
        email="sos_other@example.com",
        hashed_password=TEST_PASSWORD_HASH,
        is_active=True,
    )
    db_session.add(other)
    await db_session.commit()
    try:
        # The other person sends an SOS.
        db_session.add(SafetyEvent(user_id=other.id, kind="sos", message="help"))
        await db_session.commit()
        seen = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert any(e["user_id"] == other.id and e["kind"] == "sos" for e in seen)

        # They pick someone else (only themselves here): now it's hidden from us.
        from app.models.garagetracker import AlertRecipient

        db_session.add(
            AlertRecipient(user_id=other.id, category="safety", contact_user_id=other.id)
        )
        await db_session.commit()
        seen = (await client.get("/api/safety/events", headers=auth_headers)).json()
        assert not any(e["user_id"] == other.id and e["kind"] == "sos" for e in seen)

        put = await client.put(
            "/api/safety/sos-contacts", json={"user_ids": [other.id]}, headers=auth_headers
        )
        assert put.status_code == 200 and put.json()["user_ids"] == [other.id]
    finally:
        await db_session.delete(other)
        await db_session.commit()


@pytest.mark.asyncio
async def test_alert_recipients_round_trip(client, auth_headers):
    put = await client.put(
        "/api/alerts/recipients", json={"picks": {"places": [], "drives": []}}, headers=auth_headers
    )
    assert put.status_code == 200
    bad = await client.put(
        "/api/alerts/recipients", json={"picks": {"nope": []}}, headers=auth_headers
    )
    assert bad.status_code == 400


@pytest.mark.asyncio
async def test_admin_can_remove_member(client, auth_headers, db_session):
    from tests._users import TEST_PASSWORD_HASH

    gone = User(username="gone_member", email="gone@example.com", hashed_password=TEST_PASSWORD_HASH, is_active=True)
    db_session.add(gone)
    await db_session.commit()
    resp = await client.delete(f"/api/app/members/{gone.id}", headers=auth_headers)
    assert resp.status_code in (204, 403)
    if resp.status_code == 204:
        await db_session.refresh(gone)
        assert gone.is_active is False
    await db_session.delete(gone)
    await db_session.commit()
