"""Builds the app's built-in list of vehicle models (Resources/VehicleModels.json).

Runs on the build Mac before each build. The list comes from NHTSA's free,
public vPIC database, and goes inside the app, so picking a model never needs
the internet or your server. If NHTSA can't be reached the build carries on
and the app uses its short built-in list.

    python3 scripts/vehicle_models.py GarageTracker/Resources/VehicleModels.json
"""

import json
import sys
import time
import urllib.parse
import urllib.request

AUTO = [
    "Acura", "Alfa Romeo", "Aston Martin", "Audi", "Bentley", "BMW", "Buick", "Cadillac", "Chevrolet",
    "Chrysler", "Dodge", "Ferrari", "Fiat", "Ford", "Genesis", "GMC", "Honda", "Hummer", "Hyundai",
    "Infiniti", "Jaguar", "Jeep", "Kia", "Lamborghini", "Land Rover", "Lexus", "Lincoln", "Lucid",
    "Maserati", "Mazda", "McLaren", "Mercedes-Benz", "Mercury", "Mini", "Mitsubishi", "Nissan",
    "Oldsmobile", "Polestar", "Pontiac", "Porsche", "Ram", "Rivian", "Rolls-Royce", "Saab", "Saturn",
    "Scion", "Subaru", "Suzuki", "Tesla", "Toyota", "Volkswagen", "Volvo", "Freightliner",
    "International", "Isuzu", "Kenworth", "Mack", "Peterbilt", "Western Star",
]
MOTO = [
    "Harley-Davidson", "Honda", "Yamaha", "Kawasaki", "Suzuki", "Ducati", "BMW", "Triumph", "KTM",
    "Indian", "Aprilia", "Husqvarna", "Royal Enfield", "Can-Am", "Moto Guzzi", "Vespa", "Piaggio",
    "Zero", "Polaris", "Arctic Cat",
]
RV = ["Winnebago", "Thor", "Jayco", "Forest River", "Newmar", "Tiffin", "Fleetwood", "Coachmen", "Airstream", "Blue Bird", "Prevost"]

API = "https://vpic.nhtsa.dot.gov/api/vehicles/"


def get(path):
    for attempt in range(3):
        try:
            with urllib.request.urlopen(API + path + ("&" if "?" in path else "?") + "format=json", timeout=30) as r:
                return json.load(r).get("Results", [])
        except Exception as error:  # noqa: BLE001 - keep going, try again
            print("  retry", path, error, file=sys.stderr)
            time.sleep(2 + attempt * 2)
    return []


def models(make, vehicle_type=None):
    quoted = urllib.parse.quote(make)
    if vehicle_type:
        rows = get(f"GetModelsForMakeYear/make/{quoted}/vehicletype/{urllib.parse.quote(vehicle_type)}")
    else:
        rows = get(f"GetModelsForMake/{quoted}")
    names = {r.get("Model_Name", "").strip() for r in rows}
    return sorted((n for n in names if n), key=str.lower)


def main():
    out = sys.argv[1]
    data = {"auto": {}, "moto": {}, "rv": {}}
    for make in AUTO:
        data["auto"][make] = models(make)
        print(make, len(data["auto"][make]))
    for make in MOTO:
        found = models(make, "motorcycle") + models(make, "off road vehicle")
        data["moto"][make] = sorted(set(found), key=str.lower)
        print(make, len(data["moto"][make]))
    for make in RV:
        data["rv"][make] = models(make)
        print(make, len(data["rv"][make]))
    total = sum(len(v) for group in data.values() for v in group.values())
    if total < 200:
        print("Too few models came back; keeping the app's built-in list.")
        return
    with open(out, "w") as f:
        json.dump(data, f, separators=(",", ":"))
    print("Wrote", total, "models to", out)


if __name__ == "__main__":
    main()
