"""GarageTracker: pausing and area-only sharing, and place alert schedules.

Adds to gt_user_map_profiles: paused_until, approx_until (nullable DATETIME;
null means sharing normally).
Adds to gt_places: alert_days (VARCHAR(7)), alert_start_min, alert_end_min
(nullable INTEGER; null means alerts every day, all day).

New tables (location views, guest links, arrival rules, weather notices) are
made by create_all.

FATAL: the mapped models select these columns.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text

FATAL = True

_COLUMNS = {
    "gt_user_map_profiles": {
        "paused_until": "TIMESTAMP",
        "approx_until": "TIMESTAMP",
    },
    "gt_places": {
        "alert_days": "VARCHAR(7)",
        "alert_start_min": "INTEGER",
        "alert_end_min": "INTEGER",
    },
}


def _get_fallback_engine() -> Engine:
    """Build a SQLite engine from environment for standalone execution."""
    db_path = os.environ.get("DATABASE_PATH")
    if db_path:
        return create_engine(f"sqlite:///{db_path}")
    data_dir = Path(os.getenv("DATA_DIR", "/data"))
    return create_engine(f"sqlite:///{data_dir / 'mygarage.db'}")


def upgrade(engine: Engine | None = None) -> None:
    """Add each column that is absent."""
    if engine is None:
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    inspector = inspect(engine)
    for table, columns in _COLUMNS.items():
        if not inspector.has_table(table):
            continue
        have = {c["name"] for c in inspector.get_columns(table)}
        with engine.begin() as conn:
            for name, kind in columns.items():
                if name not in have:
                    conn.execute(text(f"ALTER TABLE {table} ADD COLUMN {name} {kind}"))


def downgrade() -> None:  # pragma: no cover
    """Forward-only."""
    raise NotImplementedError("Migration 905 is forward-only.")


if __name__ == "__main__":
    upgrade()
