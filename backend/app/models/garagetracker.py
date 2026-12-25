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
#: "make" shows the vehicle's make as text (like "GMC") on the person's color.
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
    #: Sharing paused until then: no points are kept and the family sees
    #: "Paused". Far in the future means until turned back on.
    paused_until: Mapped[datetime | None] = mapped_column(DateTime)
    #: Only the rough area (about 2 km) is shared until then.
    approx_until: Mapped[datetime | None] = mapped_column(DateTime)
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


class AlertRecipient(Base):
    """A family member who gets one kind of someone's alerts ("who gets mine").

    category is one of the activity categories (places, drives, low_battery,
    flights, quiet, weather, safety). "safety" covers SOS, crash and I'm safe.
    When someone has picked people for a category, only those people get it;
    with nobody picked, everyone they share with does.
    """

    __tablename__ = "gt_alert_recipients"

    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    category: Mapped[str] = mapped_column(String(20), primary_key=True)
    contact_user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )


class VehiclePerson(Base):
    """Whose vehicle it is: the person it belongs to on the family map.

    Picked in the garage ("Whose is it?"). The vehicle shows that person as its
    usual driver, and that person's map look can use it (photo or make).
    """

    __tablename__ = "gt_vehicle_people"

    vin: Mapped[str] = mapped_column(
        String(17), ForeignKey("vehicles.vin", ondelete="CASCADE"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    updated_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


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
    #: Days alerts are sent, Monday first ("1111100" for weekdays); None for every day.
    alert_days: Mapped[str | None] = mapped_column(String(7))
    #: Alerts only between these times (minutes after midnight, household time);
    #: None for all day.
    alert_start_min: Mapped[int | None] = mapped_column(Integer)
    alert_end_min: Mapped[int | None] = mapped_column(Integer)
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


class Circle(Base):
    """A group of people who see each other (Family, Friends...).

    With no circles at all, everyone on the server sees everyone (the old
    behaviour). Once circles exist, you see the people who share a circle with you.
    """

    __tablename__ = "gt_circles"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(60), nullable=False)
    #: "full" (live location, history, driving reports) or "light" (live
    #: location only).
    sharing: Mapped[str] = mapped_column(String(8), nullable=False, default="full")
    #: A temporary group (a road trip) stops counting after this; None for never.
    ends_at: Mapped[datetime | None] = mapped_column(DateTime)
    created_by: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class CircleMember(Base):
    __tablename__ = "gt_circle_members"

    circle_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_circles.id", ondelete="CASCADE"), primary_key=True
    )
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True, index=True
    )


#: What a safety event is about.
SAFETY_KINDS = ("sos", "crash", "checkin", "low_battery", "speeding", "flight", "quiet", "weather")


class SafetyEvent(Base):
    """SOS, a possible crash, a check-in, low battery or speeding."""

    __tablename__ = "gt_safety_events"
    __table_args__ = (Index("ix_gt_safety_events_user_created", "user_id", "created_at"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    kind: Mapped[str] = mapped_column(String(16), nullable=False)
    latitude: Mapped[float | None] = mapped_column(Float)
    longitude: Mapped[float | None] = mapped_column(Float)
    message: Mapped[str] = mapped_column(String(300), nullable=False, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)
    #: When the person said they're OK (SOS and crash only).
    resolved_at: Mapped[datetime | None] = mapped_column(DateTime)


class DriveSummary(Base):
    """One drive's safety numbers, sent by the phone app after the drive."""

    __tablename__ = "gt_drive_summaries"
    __table_args__ = (Index("ix_gt_drive_summaries_user_start", "user_id", "started_at"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    #: The phone's own id for the trip, so sending twice doesn't count twice.
    client_id: Mapped[str] = mapped_column(String(40), nullable=False)
    vin: Mapped[str | None] = mapped_column(String(17))
    started_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    ended_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)
    distance_km: Mapped[float] = mapped_column(Float, nullable=False, default=0)
    max_speed_kmh: Mapped[float] = mapped_column(Float, nullable=False, default=0)
    hard_brakes: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    rapid_accels: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    speeding_seconds: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    phone_seconds: Mapped[int] = mapped_column(Integer, nullable=False, default=0)
    score: Mapped[int] = mapped_column(Integer, nullable=False, default=100)


class LocationView(Base):
    """Someone looked at someone else's location (for "Who looked at me")."""

    __tablename__ = "gt_location_views"
    __table_args__ = (Index("ix_gt_location_views_viewed_at", "viewed_id", "at"),)

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    viewer_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    viewed_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class ShareLink(Base):
    """A guest link: anyone with it sees this person's location until it expires."""

    __tablename__ = "gt_share_links"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    #: SHA-256 of the link's secret; the secret itself is never stored.
    token_hash: Mapped[str] = mapped_column(String(64), nullable=False, unique=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False, index=True
    )
    label: Mapped[str] = mapped_column(String(60), nullable=False, default="")
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)
    expires_at: Mapped[datetime] = mapped_column(DateTime, nullable=False)


class ArrivalRule(Base):
    """ "Alert if Sam isn't at School by 8:00 on weekdays" (arrive_by), or a
    curfew: "...isn't Home at 10 PM" (be_at)."""

    __tablename__ = "gt_arrival_rules"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), nullable=False
    )
    place_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_places.id", ondelete="CASCADE"), nullable=False
    )
    #: "arrive_by" or "be_at".
    kind: Mapped[str] = mapped_column(String(10), nullable=False, default="arrive_by")
    #: Monday first, "1" for days it applies.
    days: Mapped[str] = mapped_column(String(7), nullable=False, default="1111100")
    #: Minutes after midnight, household time.
    minute: Mapped[int] = mapped_column(Integer, nullable=False)
    enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    #: The household date (YYYY-MM-DD) it was last checked, so it runs once a day.
    last_checked: Mapped[str | None] = mapped_column(String(10))
    created_by: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class WeatherNotice(Base):
    """A weather warning already sent for someone, so it's sent once."""

    __tablename__ = "gt_weather_notices"

    alert_id: Mapped[str] = mapped_column(String(200), primary_key=True)
    user_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="CASCADE"), primary_key=True
    )
    sent_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class Pet(Base):
    """A family pet: a photo and details ready to send if it gets lost."""

    __tablename__ = "gt_pets"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(60), nullable=False)
    #: "dog", "cat", "bird", "other".
    kind: Mapped[str] = mapped_column(String(10), nullable=False, default="dog")
    #: Collar, microchip, anything else that helps someone recognise it.
    description: Mapped[str] = mapped_column(String(500), nullable=False, default="")
    breed: Mapped[str] = mapped_column(String(60), nullable=False, default="")
    color: Mapped[str] = mapped_column(String(60), nullable=False, default="")
    weight_kg: Mapped[float | None] = mapped_column(Float)
    #: "male", "female" or "".
    sex: Mapped[str] = mapped_column(String(8), nullable=False, default="")
    birthday: Mapped[str | None] = mapped_column(String(10))
    #: PNG/JPEG under <data>/avatars, or None.
    photo_filename: Mapped[str | None] = mapped_column(String(100))
    #: Lost since then (None when home safe), and where it was last seen.
    lost_since: Mapped[datetime | None] = mapped_column(DateTime)
    lost_latitude: Mapped[float | None] = mapped_column(Float)
    lost_longitude: Mapped[float | None] = mapped_column(Float)
    created_by: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class TrackedItem(Base):
    """Keys, a bag, a bike: where it is, from a GPS tracker on it (any
    Traccar-compatible one), or where someone last marked it."""

    __tablename__ = "gt_items"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    name: Mapped[str] = mapped_column(String(60), nullable=False)
    #: "keys", "bag", "wallet", "bike", "luggage", "other".
    icon: Mapped[str] = mapped_column(String(10), nullable=False, default="other")
    device_id: Mapped[str | None] = mapped_column(
        String(20), ForeignKey("livelink_devices.device_id", ondelete="SET NULL")
    )
    latitude: Mapped[float | None] = mapped_column(Float)
    longitude: Mapped[float | None] = mapped_column(Float)
    seen_at: Mapped[datetime | None] = mapped_column(DateTime)
    battery_pct: Mapped[float | None] = mapped_column(Float)
    created_by: Mapped[int | None] = mapped_column(
        Integer, ForeignKey("users.id", ondelete="SET NULL")
    )
    created_at: Mapped[datetime] = mapped_column(DateTime, nullable=False, default=utc_now)


class PetRoutine(Base):
    """ "Morning walk, every day at 7:00": a reminder to the family."""

    __tablename__ = "gt_pet_routines"

    id: Mapped[int] = mapped_column(Integer, primary_key=True, autoincrement=True)
    pet_id: Mapped[int] = mapped_column(
        Integer, ForeignKey("gt_pets.id", ondelete="CASCADE"), nullable=False, index=True
    )
    title: Mapped[str] = mapped_column(String(60), nullable=False)
    #: Minutes after midnight, household time.
    minute: Mapped[int] = mapped_column(Integer, nullable=False)
    #: Monday first.
    days: Mapped[str] = mapped_column(String(7), nullable=False, default="1111111")
    notes: Mapped[str] = mapped_column(String(200), nullable=False, default="")
    enabled: Mapped[bool] = mapped_column(Boolean, nullable=False, default=True)
    last_sent: Mapped[str | None] = mapped_column(String(10))
