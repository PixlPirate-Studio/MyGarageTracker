/**
 * Map looks (GarageTracker): which background the maps draw.
 *
 * - auto / light / dark: OpenFreeMap's street map (free, no key), repainted
 *   in the calm "Kite" look (see kiteLook.ts), by day or by night.
 * - satellite: Esri World Imagery aerial photos (free to view, no key,
 *   credited in the corner as Esri asks).
 * - hybrid: the same photos with road and place-name labels on top.
 *
 * The choice is kept in this browser and shared by every map on the site.
 */
import { useCallback, useSyncExternalStore } from "react";
import type { Map as MapLibreMap, StyleSpecification } from "maplibre-gl";
import { paintKiteLook, type KitePaint } from "./kiteLook";

export type MapLook = "auto" | "light" | "dark" | "satellite" | "hybrid";

export const MAP_LOOKS: { id: MapLook; label: string }[] = [
  { id: "auto", label: "Auto" },
  { id: "light", label: "Light" },
  { id: "dark", label: "Dark" },
  { id: "satellite", label: "Satellite" },
  { id: "hybrid", label: "Hybrid" },
];

const STYLE_STREETS = "https://tiles.openfreemap.org/styles/liberty";
const ESRI = "https://server.arcgisonline.com/ArcGIS/rest/services";
const ESRI_CREDIT =
  "Imagery © Esri, Maxar, Earthstar Geographics, and the GIS User Community";

function rasterSource(path: string): StyleSpecification["sources"][string] {
  return {
    type: "raster",
    tiles: [`${ESRI}/${path}/MapServer/tile/{z}/{y}/{x}`],
    tileSize: 256,
    maxzoom: 19,
    attribution: ESRI_CREDIT,
  };
}

function aerialStyle(labels: boolean): StyleSpecification {
  const sources: StyleSpecification["sources"] = {
    imagery: rasterSource("World_Imagery"),
  };
  const layers: StyleSpecification["layers"] = [
    { id: "imagery", type: "raster", source: "imagery" },
  ];
  if (labels) {
    sources.roads = rasterSource("Reference/World_Transportation");
    sources.places = rasterSource("Reference/World_Boundaries_and_Places");
    layers.push(
      { id: "roads", type: "raster", source: "roads" },
      { id: "places", type: "raster", source: "places" },
    );
  }
  return { version: 8, sources, layers };
}

/** What to hand MapLibre for a look. `dark` is the app theme, for "auto". */
export function styleFor(
  look: MapLook,
  _dark: boolean,
): string | StyleSpecification {
  switch (look) {
    case "satellite":
      return aerialStyle(false);
    case "hybrid":
      return aerialStyle(true);
    default:
      return STYLE_STREETS;
  }
}

/** Which Kite paint a street map gets, or null for the aerial photos. */
export function paintFor(look: MapLook, dark: boolean): KitePaint | null {
  if (look === "satellite" || look === "hybrid") return null;
  if (look === "light") return "light";
  if (look === "dark") return "dark";
  return dark ? "dark" : "light";
}

/** A key that changes whenever the map has to be reloaded and repainted. */
export function lookKey(look: MapLook, dark: boolean): string {
  return `${JSON.stringify(styleFor(look, dark))}|${paintFor(look, dark) ?? ""}`;
}

/** Repaint after a style load, when it's a street map. */
export function applyPaint(map: MapLibreMap, paint: KitePaint | null): void {
  if (paint) paintKiteLook(map, paint);
}

const KEY = "gt-map-look";
const EVENT = "gt-map-look-changed";

function readLook(): MapLook {
  try {
    const saved = window.localStorage.getItem(KEY);
    if (MAP_LOOKS.some((l) => l.id === saved)) return saved as MapLook;
  } catch {
    // Storage blocked: just use the default.
  }
  return "auto";
}

function subscribe(onChange: () => void): () => void {
  window.addEventListener(EVENT, onChange);
  window.addEventListener("storage", onChange);
  return () => {
    window.removeEventListener(EVENT, onChange);
    window.removeEventListener("storage", onChange);
  };
}

/** The chosen look, and a setter that every open map follows. */
export function useMapLook(): [MapLook, (look: MapLook) => void] {
  const look = useSyncExternalStore(
    subscribe,
    readLook,
    () => "auto" as MapLook,
  );
  const set = useCallback((next: MapLook) => {
    try {
      window.localStorage.setItem(KEY, next);
    } catch {
      // Not saved, but this page still switches.
    }
    window.dispatchEvent(new Event(EVENT));
  }, []);
  return [look, set];
}

/** Start MapLibre's "i" credits folded up; it opens when tapped. */
export function foldAttribution(container: HTMLElement): void {
  container
    .querySelectorAll(".maplibregl-ctrl-attrib.maplibregl-compact-show")
    .forEach((el) => el.classList.remove("maplibregl-compact-show"));
}
