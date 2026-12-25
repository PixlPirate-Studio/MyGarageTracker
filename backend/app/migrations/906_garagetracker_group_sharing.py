"""GarageTracker: group sharing levels and temporary groups.

Adds to gt_circles: sharing (VARCHAR(8), default "full", so existing groups
keep sharing everything) and ends_at (nullable; null = never ends).

New tables (pets, items) are made by create_all.

FATAL: the mapped models select these columns.
"""

from __future__ import annotations

import os
from pathlib import Path

from sqlalchemy import Engine, create_engine, inspect, text

FATAL = True

_COLUMNS = {
    "gt_circles": {
        "sharing": "VARCHAR(8) NOT NULL DEFAULT 'full'",
        "ends_at": "TIMESTAMP",
    },
}
# gt_pets is new in this release too (create_all makes it with every column);
# these only matter for a server that ran a pre-release build.
_COLUMNS["gt_pets"] = {
    "breed": "VARCHAR(60) NOT NULL DEFAULT ''",
    "color": "VARCHAR(60) NOT NULL DEFAULT ''",
    "weight_kg": "FLOAT",
    "sex": "VARCHAR(8) NOT NULL DEFAULT ''",
    "birthday": "VARCHAR(10)",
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
    raise NotImplementedError("Migration 906 is forward-only.")


if __name__ == "__main__":
    upgrade()
