"""GarageTracker additions: driver profiles, phone tracker drivers, last driver.

Kept in their own tables instead of new columns on users, vehicles and
livelink_devices, so the upstream MyGarage tables (and everything that reads,
exports or restores them) stay exactly as they were.
"""

from __future__ import annotations

from datetime import datetime

from sqlalchemy import Boolean, DateTime, Float, ForeignKey, Index, Integer, String
from sqlalchemy.orm import Mapped, mapped_column

from app.database import Base
from app.utils.datetime_utils import utc_now

#: How a person appears on the live map.
MARKER_STYLES = ("photo", "avatar", "vehicle_photo", "make", "icon", "custom")
#: Vehicle icon choices; "auto" picks from the vehicle type.
MARKER_ICONS = ("auto", "car", "truck", "suv", "motorcycle", "van", "bus", "bicycle", "walk")


class UserMapProfile(Base):
    """A person's driver photo and how they want to appear on the map."""

    __tablename__ = "gt_user_map_profiles"

    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    #: The name shown on the map, tiles and alerts, or None to use the
    #: account's full name. Separate from the login, so changing it never
    #: affects signing in, and an OIDC login doesn't overwrite it.
    display_name: Mapped[str | None] = mapped_column(String(60))
    #: Your own map icon (a picture you upload just for the map), a PNG under
    #: <data>/avatars, or None. Shown when marker_style is "custom".
    marker_image_filename: Mapped[str | None] = mapped_column(String(100))
    #: File name under <data>/avatars, or None for no photo.
    avatar_filename: Mapped[str | None] = mapped_column(String(100))
    marker_style: Mapped[str] = mapped_column(String(16), nullable=False, default="icon")
    marker_icon: Mapped[str] = mapped_column(String(16), nullable=False, default="auto")
    #: "#rrggbb", or None to use the vehicle's own colour.
    marker_color: Mapped[str | None] = mapped_column(String(9))
    #: Let other people on this server see where you are.
    share_location: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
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
    #: When the phone's location also counts as the vehicle's: "always", or
    #: "driving" (only while moving at driving speed, plus a short tail).
    vehicle_mode: Mapped[str] = mapped_column(String(10), nullable=False, default="always")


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


class Place(Base):
    """A named spot (home, work, school) with a radius, for arrive/leave alerts."""

    __tablename__ = "gt_places"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(80), nullable=False)
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    radius_m: Mapped[int] = mapped_column(Integer, nullable=False, default=150)
    #: Send a notification when a vehicle arrives or leaves.
    notify: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    created_by: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class PlacePresence(Base):
    """Whether a vehicle is currently inside a place, to spot arrivals and departures."""

    __tablename__ = "gt_place_presence"

    vin: Mapped[str] = mapped_column(
        String(17), ForeignKey("vehicles.vin", ondelete="CASCADE"), primary_key=True
    )
    place_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_places.id", ondelete="CASCADE"), primary_key=True
    )
    inside: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    changed_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class PlaceEvent(Base):
    """One arrival or departure, for the activity feed and the timeline."""

    __tablename__ = "gt_place_events"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    vin: Mapped[str] = mapped_column(
        String(17), ForeignKey("vehicles.vin", ondelete="CASCADE"), nullable=False, index=True
    )
    place_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_places.id", ondelete="CASCADE"), nullable=False
    )
    #: "arrived" or "left".
    kind: Mapped[str] = mapped_column(String(8), nullable=False)
    driver_user_id: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="SET NULL")
    )
    at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now, index=True)


class PersonPoint(Base):
    """Where a person's phone was (Life360-style location history)."""

    __tablename__ = "gt_person_points"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    latitude: Mapped[float] = mapped_column(Float, nullable=False)
    longitude: Mapped[float] = mapped_column(Float, nullable=False)
    timestamp: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    speed_kmh: Mapped[float | None] = mapped_column(Float)
    battery_pct: Mapped[float | None] = mapped_column(Float)
    #: "traccar" (a phone tracker) or "browser" (Share Location).
    source: Mapped[str] = mapped_column(String(10), nullable=False, default="traccar")
    #: The vehicle it also counted for, if any.
    vin: Mapped[str | None] = mapped_column(String(17))

    __table_args__ = (Index("ix_gt_person_points_user_ts", "user_id", "timestamp"),)


class PersonPresence(Base):
    """Whether a person is inside a place right now."""

    __tablename__ = "gt_person_presence"

    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    place_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_places.id", ondelete="CASCADE"), primary_key=True
    )
    inside: Mapped[bool] = mapped_column(Boolean, nullable=False, default=False)
    changed_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class PersonPlaceEvent(Base):
    """A person arriving at or leaving a place."""

    __tablename__ = "gt_person_place_events"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    place_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_places.id", ondelete="CASCADE"), nullable=False
    )
    kind: Mapped[str] = mapped_column(String(8), nullable=False)
    #: The vehicle they were in, when known.
    vin: Mapped[str | None] = mapped_column(String(17))
    at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now, index=True)


class AppDevice(Base):
    """A signed-in GarageTracker phone app.

    The app keeps a long-lived device key (only its SHA-256 is stored) and
    trades it for a short session whenever it needs one, so phones stay signed
    in without keeping a password. Removing the row signs that phone out.
    """

    __tablename__ = "gt_app_devices"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    name: Mapped[str] = mapped_column(String(80), nullable=False)
    key_hash: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)
    last_used_at: Mapped[datetime | None] = mapped_column(DateTime)


class AppPairCode(Base):
    """A one-time code shown as a QR code on the website, to sign in the app."""

    __tablename__ = "gt_app_pair_codes"

    code_hash: Mapped[str] = mapped_column(String(64), primary_key=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
