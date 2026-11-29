"""Phone tracker (Traccar protocol) source lifecycle.

GarageTracker addition, modelled on `torque_service.py`: create a
kind='traccar' device linked to a vehicle and resolve its secret identifier.
"""

import secrets

from sqlalchemy import select
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.livelink_device import LiveLinkDevice
from app.services.livelink_service import LiveLinkService

#: No 0/o/1/l, so the identifier survives being read off one screen and
#: typed into a phone. 16 characters from 32 symbols is 80 bits.
_ALPHABET = "abcdefghijkmnpqrstuvwxyz23456789"
_IDENTIFIER_LENGTH = 16


def generate_identifier() -> str:
    """A new random device identifier, e.g. ``mgt-k3v9xq2m7hc4tn8p``."""
    return "mgt-" + "".join(secrets.choice(_ALPHABET) for _ in range(_IDENTIFIER_LENGTH))


class TraccarService:
    """Create phone tracker sources and resolve their identifiers."""

    def __init__(self, db: AsyncSession):
        self.db = db

    async def create_source(
        self, vin: str | None, label: str | None = None
    ) -> tuple[LiveLinkDevice, str]:
        """Create a kind='traccar' device for ``vin`` (None: a person's own phone).

        Returns (device, raw_identifier). The identifier is shown once; only
        its hash is stored.
        """
        device_id = "tc_" + secrets.token_hex(4)
        identifier = generate_identifier()
        device = LiveLinkDevice(
            device_id=device_id,
            vin=vin,
            kind="traccar",
            label=label or "Phone tracker",
            device_token_hash=LiveLinkService.hash_token(identifier),
            enabled=True,
            device_status="unknown",
            ecu_status="unknown",
        )
        self.db.add(device)
        await self.db.flush()
        return device, identifier

    async def resolve_by_identifier(self, identifier: str) -> LiveLinkDevice | None:
        """An enabled kind='traccar' device for a raw identifier, or None."""
        if not identifier:
            return None
        result = await self.db.execute(
            select(LiveLinkDevice).where(
                LiveLinkDevice.device_token_hash == LiveLinkService.hash_token(identifier.strip()),
                LiveLinkDevice.kind == "traccar",
                LiveLinkDevice.enabled.is_(True),
            )
        )
        return result.scalar_one_or_none()
