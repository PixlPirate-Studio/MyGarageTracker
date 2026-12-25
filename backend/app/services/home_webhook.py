"""Tell Home Assistant (or anything with a webhook) about SOS alerts.

Set `home_assistant_webhook_url` (Safety page on the website, admins) to a
Home Assistant webhook, like http://homeassistant.local:8123/api/webhook/garagetracker_sos.
Each SOS, possible crash and "I'm safe" is POSTed there as JSON right away,
so an automation can show it on a wall tablet, flash lights, and so on.
"""

from __future__ import annotations

import logging

import httpx
from sqlalchemy.ext.asyncio import AsyncSession

from app.services.post_commit import after_commit

logger = logging.getLogger(__name__)

SETTING = "home_assistant_webhook_url"


def notify_home(db: AsyncSession, payload: dict) -> None:
    """Send `payload` to the webhook after the current commit (if one is set)."""

    async def _send(own: AsyncSession) -> None:
        from app.services.settings_service import SettingsService

        row = await SettingsService.get(own, SETTING)
        url = (row.value or "").strip() if row is not None else ""
        if not url.startswith(("http://", "https://")):
            return
        try:
            async with httpx.AsyncClient(timeout=8.0) as client:
                await client.post(url, json=payload)
        except httpx.HTTPError as exc:
            logger.info("Home Assistant webhook failed: %s", exc)

    after_commit(db, _send, label="home assistant webhook")
