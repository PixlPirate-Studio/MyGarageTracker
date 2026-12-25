"""Phone tracker ingest (Traccar / OsmAnd protocol).

GarageTracker addition. Point the Traccar Client app's "Server URL" at
``https://<your server>/api/v1/traccar`` and set its "Device identifier" to the
identifier shown when you add a phone tracker to a vehicle.

Device auth is the identifier itself (the OsmAnd protocol has nowhere else to
put a secret), so it's redacted from access logs like the Torque token.
"""

import json
import logging
import re
from collections.abc import Mapping

from fastapi import APIRouter, Depends, Request, Response
from sqlalchemy.ext.asyncio import AsyncSession

from app.database import get_db
from app.models.garagetracker import PhoneTrackerDriver
from app.services.driver_profile_service import DriverProfileService
from app.services.livelink_ingest import ingest
from app.services.livelink_sources.base import HttpEnvelope
from app.services.livelink_sources.traccar import TraccarModule, parse_query
from app.services.person_tracking_service import PersonTrackingService
from app.services.traccar_service import TraccarService
from app.utils.datetime_utils import utc_now

logger = logging.getLogger(__name__)

router = APIRouter(prefix="/api/v1/traccar", tags=["traccar"])

_IDENTIFIER_RE = re.compile(r"(/api/v1/traccar/?\?[^\s\"]*?\b(?:id|deviceid)=)[^&\s\"]+")
_MAX_BODY = 64 * 1024


def redact_traccar_identifier(text: str) -> str:
    """Hide the device identifier in a logged ingest URL."""
    return _IDENTIFIER_RE.sub(r"\1<redacted>", text)


class TraccarIdentifierRedactionFilter(logging.Filter):
    """Redact phone tracker identifiers from access log records."""

    def filter(self, record: logging.LogRecord) -> bool:
        message = record.getMessage()
        redacted = redact_traccar_identifier(message)
        if redacted != message:
            record.msg = redacted
            record.args = ()
        return True


async def _ingest(params: Mapping[str, str], db: AsyncSession) -> Response:
    position = parse_query(params)
    if position is None:
        # Malformed or no fix yet. 200 so the phone doesn't retry it forever.
        return Response(status_code=200)
    device = await TraccarService(db).resolve_by_identifier(position.identifier)
    if device is None:
        return Response(content="Unknown device", media_type="text/plain", status_code=403)

    now = utc_now().replace(tzinfo=None)
    timestamp = min(position.timestamp, now) if position.timestamp else now
    link = await db.get(PhoneTrackerDriver, device.device_id)
    people = PersonTrackingService(db)

    # Does this report also count as the vehicle's position? Not while its
    # carrier has paused or is sharing their area only: the vehicle would
    # give them away.
    hidden = False
    if link is not None:
        from app.services.privacy_service import sharing_state

        state = await sharing_state(db, link.user_id)
        hidden = state.paused or state.approximate
    follow = (
        bool(device.vin)
        and not hidden
        and await people.should_follow_vehicle(
            link, device.vin or "", position.speed_kmh, timestamp
        )
    )

    # GarageTracker: the person carrying the phone always gets the point.
    if link is not None:
        await people.record(
            link.user_id,
            position.latitude,
            position.longitude,
            timestamp,
            speed_kmh=position.speed_kmh,
            battery_pct=position.phone_battery_pct,
            source="traccar",
            vin=device.vin if follow else None,
        )

    # A GPS tracker on one of the family's items (keys, a bag, a bike).
    if link is None and not device.vin:
        from app.routes.pets_items import record_item_report

        await record_item_report(
            db,
            device.device_id,
            position.latitude,
            position.longitude,
            timestamp,
            position.phone_battery_pct,
        )

    outcome = None
    if follow and device.vin:
        # The carrier becomes the vehicle's last driver, before the point is
        # stored, so a place arrival it triggers names them.
        if link is not None:
            await DriverProfileService(db).record_last_driver(device.vin, link.user_id)
        outcome = await ingest(
            TraccarModule(), HttpEnvelope(token=position.identifier, params=params), db
        )
    else:
        device.last_seen = now
    await db.commit()
    if outcome is not None and outcome.reason == "livelink_disabled":
        logger.warning("Phone tracker data dropped: LiveLink is turned off in Settings")
    return Response(status_code=200)


@router.get("")
@router.get("/")
async def traccar_ingest_get(request: Request, db: AsyncSession = Depends(get_db)) -> Response:
    """OsmAnd protocol over GET: everything in the query string."""
    return await _ingest(request.query_params, db)


@router.post("")
@router.post("/")
async def traccar_ingest_post(request: Request, db: AsyncSession = Depends(get_db)) -> Response:
    """OsmAnd protocol over POST: query string, form body, or JSON body."""
    params: dict[str, str] = dict(request.query_params)
    body = await request.body()
    if body and len(body) <= _MAX_BODY:
        content_type = request.headers.get("content-type", "")
        if "json" in content_type or body.lstrip().startswith(b"{"):
            try:
                json.loads(body)
                params["_body"] = body.decode("utf-8", errors="replace")
            except ValueError:
                pass
        else:
            try:
                form = await request.form()
                for key, value in form.items():
                    params.setdefault(key, str(value))
            except Exception:
                pass
    return await _ingest(params, db)
