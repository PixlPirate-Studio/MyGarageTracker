"""GarageTracker: driver profiles, phone tracker drivers and last drivers.

Three new tables, created by Base.metadata.create_all before the runner on a
real start, so this migration's has_table guards skip there. It exists so a
database built only by migrations has them too. Numbered 900+ so GarageTracker
migrations never collide with upstream MyGarage numbers. Non-FATAL: nothing
upstream reads these tables.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text


def _get_fallback_engine() -> Engine:
    """Build a SQLite engine from environment for standalone execution."""
    db_path = os.environ.get("DATABASE_PATH")
    if db_path:
        return create_engine(f"sqlite:///{db_path}")
    data_dir = Path(os.getenv("DATA_DIR", "/data"))
    return create_engine(f"sqlite:///{data_dir / 'mygarage.db'}")


def upgrade(engine: Engine | None = None) -> None:
    """Create the three GarageTracker tables when absent."""
    if engine is None:
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    ts = "TIMESTAMP" if engine.dialect.name == "postgresql" else "DATETIME"
    inspector = inspect(engine)
    with engine.begin() as conn:
        if not inspector.has_table("gt_user_map_profiles"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_user_map_profiles (
                    user_id INTEGER PRIMARY KEY REFERENCES users(id) ON DELETE CASCADE,
                    avatar_filename VARCHAR(100),
                    marker_style VARCHAR(16) NOT NULL DEFAULT 'icon',
                    marker_icon VARCHAR(16) NOT NULL DEFAULT 'auto',
                    marker_color VARCHAR(9),
                    updated_at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
            """)
            )
        if not inspector.has_table("gt_phone_tracker_drivers"):
            conn.execute(
                text("""
                CREATE TABLE gt_phone_tracker_drivers (
                    device_id VARCHAR(20) PRIMARY KEY
                        REFERENCES livelink_devices(device_id) ON DELETE CASCADE,
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE
                )
            """)
            )
        if not inspector.has_table("gt_vehicle_last_drivers"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_vehicle_last_drivers (
                    vin VARCHAR(17) PRIMARY KEY REFERENCES vehicles(vin) ON DELETE CASCADE,
                    user_id INTEGER NOT NULL REFERENCES users(id) ON DELETE CASCADE,
                    seen_at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
            """)
            )


def downgrade() -> None:  # pragma: no cover
    """Forward-only."""
    raise NotImplementedError("Migration 900 is forward-only.")


if __name__ == "__main__":
    upgrade()
