"""GarageTracker: places (geofences), presence and arrive/leave events.

Created by Base.metadata.create_all before the runner on a real start, so the
has_table guards skip there; this keeps a migrations-only database complete.
Non-FATAL: nothing upstream reads these tables.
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
    """Create the place tables when absent."""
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
    with engine.begin() as conn:
        if not inspector.has_table("gt_places"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_places (
                    id {pk},
                    name VARCHAR(80) NOT NULL,
                    latitude {real} NOT NULL,
                    longitude {real} NOT NULL,
                    radius_m INTEGER NOT NULL DEFAULT 150,
                    notify BOOLEAN NOT NULL DEFAULT {true},
                    created_by INTEGER REFERENCES users(id) ON DELETE SET NULL,
                    created_at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
            """)
            )
        if not inspector.has_table("gt_place_presence"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_place_presence (
                    vin VARCHAR(17) NOT NULL REFERENCES vehicles(vin) ON DELETE CASCADE,
                    place_id INTEGER NOT NULL REFERENCES gt_places(id) ON DELETE CASCADE,
                    inside BOOLEAN NOT NULL DEFAULT {false},
                    changed_at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP,
                    PRIMARY KEY (vin, place_id)
                )
            """)
            )
        if not inspector.has_table("gt_place_events"):
            conn.execute(
                text(f"""
                CREATE TABLE gt_place_events (
                    id {pk},
                    vin VARCHAR(17) NOT NULL REFERENCES vehicles(vin) ON DELETE CASCADE,
                    place_id INTEGER NOT NULL REFERENCES gt_places(id) ON DELETE CASCADE,
                    kind VARCHAR(8) NOT NULL,
                    driver_user_id INTEGER REFERENCES users(id) ON DELETE SET NULL,
                    at {ts} NOT NULL DEFAULT CURRENT_TIMESTAMP
                )
            """)
            )
            conn.execute(text("CREATE INDEX ix_gt_place_events_vin ON gt_place_events (vin)"))
            conn.execute(text("CREATE INDEX ix_gt_place_events_at ON gt_place_events (at)"))


def downgrade() -> None:  # pragma: no cover
    """Forward-only."""
    raise NotImplementedError("Migration 901 is forward-only.")


if __name__ == "__main__":
    upgrade()
