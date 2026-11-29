"""GarageTracker: people tracking (Life360-style location history).

New tables gt_person_points, gt_person_presence and gt_person_place_events
(create_all usually makes them first; the guards skip then), plus two columns
on GarageTracker tables that already exist on servers updated from 900:
gt_user_map_profiles.share_location and gt_phone_tracker_drivers.vehicle_mode.

FATAL: the mapped models select those columns, so a server without them
would fail on every driver profile and phone tracker request.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text

FATAL = True


def _get_fallback_engine() -> Engine:
    """Build a SQLite engine from environment for standalone execution."""
    db_path = os.environ.get("DATABASE_PATH")
    if db_path:
        return create_engine(f"sqlite:///{db_path}")
    data_dir = Path(os.getenv("DATA_DIR", "/data"))
    return create_engine(f"sqlite:///{data_dir / 'mygarage.db'}")


def upgrade(engine: Engine | None = None) -> None:
    """Add the people tables and the two new columns, each only when absent."""
    if engine is None:
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    pg = engine.dialect.name == "postgresql"
    ts = "TIMESTAMP" if pg else "DATETIME"
    pk = "SERIAL PRIMARY KEY" if pg else "INTEGER PRIMARY KEY AUTOINCREMENT"
    real = "DOUBLE PRECISION" if pg else "REAL"
    true = "TRUE" if pg else "1"
    false = "FALSE" if pg else "0"
    inspector = inspect(engine)

    def columns(table: str) -> set[str]:
        return (
            {c["name"] for c in inspector.get_columns(table)}
            if inspector.has_table(table)
            else set()
        )

    with engine.begin() as conn:
        if inspector.has_table("gt_user_map_profiles") and "share_location" not in columns(
            "gt_user_map_profiles"
        ):
            conn.execute(
                text(
                    "ALTER TABLE gt_user_map_profiles "
                    f"ADD COLUMN share_location BOOLEAN NOT NULL DEFAULT {true}"
                )
            )
        if inspector.has_table("gt_phone_tracker_drivers") and "vehicle_mode" not in columns(
            "gt_phone_tracker_drivers"
        ):
            conn.execute(
                text(
                    "ALTER TABLE gt_phone_tracker_drivers "
                    "ADD COLUMN vehicle_mode VARCHAR(10) NOT NULL DEFAULT 'always'"
                )
            )
        if not inspector.has_table("gt_person_points"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_person_points (
                    id {pk},
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    latitude {real} NOT NULL,
                    longitude {real} NOT NULL,
                    timestamp {ts} NOT NULL,
                    speed_kmh {real},
                    battery_pct {real},
                    source VARCHAR(10) NOT NULL DEFAULT 'traccar',
                    vin VARCHAR(17)
                )
            """)
            )
            conn.execute(
                text(
                    "CREATE INDEX ix_gt_person_points_user_ts ON gt_person_points (user_id, timestamp)"
                )
            )
        if not inspector.has_table("gt_person_presence"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_person_presence (
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    place_id INTEGER NOT NULL REFERENCES gt_places(id) ON DELETE CASCADE,
                    inside BOOLEAN NOT NULL DEFAULT {false},
                    changed_at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY (user_id, place_id)
                )
            """)
            )
        if not inspector.has_table("gt_person_place_events"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_person_place_events (
                    id {pk},
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    place_id INTEGER NOT NULL REFERENCES gt_places(id) ON DELETE CASCADE,
                    kind VARCHAR(8) NOT NULL,
                    vin VARCHAR(17),
                    at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
            """)
            )
            conn.execute(
                text(
                    "CREATE INDEX ix_gt_person_place_events_user_id ON gt_person_place_events (user_id)"
                )
            )
            conn.execute(
                text("CREATE INDEX ix_gt_person_place_events_at ON gt_person_place_events (at)")
            )


def downgrade() -> None:  # pragma: no cover
    """Forward-only."""
    raise NotImplementedError("Migration 902 is forward-only.")


if __name__ == "__main__":
    upgrade()
