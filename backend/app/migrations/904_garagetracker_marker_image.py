"""GarageTracker: your own map icon.

Adds gt_user_map_profiles.marker_image_filename (nullable). Null means no
icon of your own, so existing people see no change.

FATAL: the mapped model selects this column, so a server without it would
fail on every driver profile request.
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
    """Add the marker_image_filename column when it is absent."""
    if engine is None:
        engine = _get_fallback_engine()
        try:
            return upgrade(engine)
        finally:
            engine.dispose()

    inspector = inspect(engine)
    if not inspector.has_table("gt_user_map_profiles"):
        return
    columns = {c["name"] for c in inspector.get_columns("gt_user_map_profiles")}
    if "marker_image_filename" in columns:
        return
    with engine.begin() as conn:
        conn.execute(
            text("ALTER TABLE gt_user_map_profiles ADD COLUMN marker_image_filename VARCHAR(100)")
        )


def downgrade() -> None:  # pragma: no cover
    """Forward-only."""
    raise NotImplementedError("Migration 904 is forward-only.")


if __name__ == "__main__":
    upgrade()
