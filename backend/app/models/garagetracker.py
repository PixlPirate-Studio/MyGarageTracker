"""GarageTracker additions: driver profiles, phone tracker drivers, last driver.

Kept in their own tables instead of new columns on users, vehicles and
livelink_devices, so the upstream MyGarage tables (and everything that reads,
exports or restores them) stay exactly as they were.
"""

from __future__ import annotations

from datetime import datetime

from sqlalchemy import DateTime, ForeignKey, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base
from app.utils.datetime_utils import utc_now

#: How a person appears on the live map.
MARKER_STYLES = ("photo", "avatar", "vehicle_photo", "make", "icon")
#: Vehicle icon choices; "auto" picks from the vehicle type.
MARKER_ICONS = ("auto", "car", "truck", "suv", "motorcycle", "van")


class UserMapProfile(Base):
    """A person's driver photo and how they want to appear on the map."""

    __tablename__ = "gt_user_map_profiles"

    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    #: File name under <data>/avatars, or None for no photo.
    avatar_filename: Mapped[str | None] = mapped_column(String(100))
    marker_style: Mapped[str] = mapped_column(String(16), nullable=False, default="icon")
    marker_icon: Mapped[str] = mapped_column(String(16), nullable=False, default="auto")
    #: "#rrggbb", or None to use the vehicle's own colour.
    marker_color: Mapped[str | None] = mapped_column(String(9))
    updated_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class PhoneTrackerDriver(Base):
    """Who carries a phone tracker. Their profile shows when it reports."""

    __tablename__ = "gt_phone_tracker_drivers"

    device_id: Mapped[str] = mapped_column(
        String(20),
        ForeignKey("livelink_devices.device_id", ondelete="CASCADE"),
        primary_key=True,
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )


class VehicleLastDriver(Base):
    """The last person whose phone (or browser) reported for a vehicle."""

    __tablename__ = "gt_vehicle_last_drivers"

    vin: Mapped[str] = mapped_column(
        String(17), ForeignKey("vehicles.vin", ondelete="CASCADE"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    seen_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)
