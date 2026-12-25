"""Copies real brand logos into the app for the brands it lists.

Runs on the build Mac. The logos come from the open car-logos-dataset on
GitHub (github.com/filippofilip95/car-logos-dataset). They go inside the app
as brand-<name>.png, so the app never needs the internet or your server to
show them. Brands without a logo keep the app's own badge.

    python3 scripts/brand_logos.py <dataset folder> <output folder>
"""

import re
import shutil
import sys
from pathlib import Path


def slug(name):
    return re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")


def main():
    dataset, out = Path(sys.argv[1]), Path(sys.argv[2])
    catalog = Path(__file__).resolve().parent.parent / "GarageTracker/Core/VehicleCatalog.swift"
    names = sorted(set(re.findall(r'b\("([^"]+)"', catalog.read_text())))
    out.mkdir(parents=True, exist_ok=True)
    found = 0
    for name in names:
        for folder in ("optimized", "thumb"):
            source = dataset / "logos" / folder / f"{slug(name)}.png"
            if source.exists():
                shutil.copy(source, out / f"brand-{slug(name)}.png")
                found += 1
                break
        else:
            print("No logo for", name)
    print(f"Copied {found} of {len(names)} brand logos")


if __name__ == "__main__":
    main()
