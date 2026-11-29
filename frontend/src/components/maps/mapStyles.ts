/**
 * Map looks (GarageTracker): which background the maps draw.
 *
 * - auto / light / dark / midnight: OpenFreeMap street maps (free, no key).
 *   "Dark" is OpenFreeMap's Fiord: slate blue with clear roads and labels.
 *   "Midnight" is their near-black Dark style, for anyone who wants it.
 * - satellite: Esri World Imagery aerial photos (free to view, no key,
 *   credited in the corner as Esri asks).
 * - hybrid: the same photos with road and place-name labels on top.
 *
 * The choice is kept in this browser and shared by every map on the site.
 */
import { useCallback, useSyncExternalStore } from 'react'
import type { StyleSpecification } from 'maplibre-gl'

export type MapLook = 'auto' | 'light' | 'dark' | 'midnight' | 'satellite' | 'hybrid'

export const MAP_LOOKS: { id: MapLook; label: string }[] = [
  { id: 'auto', label: 'Follow theme' },
  { id: 'light', label: 'Light' },
  { id: 'dark', label: 'Dark' },
  { id: 'midnight', label: 'Midnight' },
  { id: 'satellite', label: 'Satellite' },
  { id: 'hybrid', label: 'Hybrid' },
]

const STYLE_LIGHT = 'https://tiles.openfreemap.org/styles/liberty'
const STYLE_DARK = 'https://tiles.openfreemap.org/styles/fiord'
const STYLE_MIDNIGHT = 'https://tiles.openfreemap.org/styles/dark'
const ESRI = 'https://server.arcgisonline.com/ArcGIS/rest/services'
const ESRI_CREDIT = 'Imagery © Esri, Maxar, Earthstar Geographics, and the GIS User Community'

function rasterSource(path: string): StyleSpecification['sources'][string] {
  return {
    type: 'raster',
    tiles: [`${ESRI}/${path}/MapServer/tile/{z}/{y}/{x}`],
    tileSize: 256,
    maxzoom: 19,
    attribution: ESRI_CREDIT,
  }
}

function aerialStyle(labels: boolean): StyleSpecification {
  const sources: StyleSpecification['sources'] = { imagery: rasterSource('World_Imagery') }
  const layers: StyleSpecification['layers'] = [{ id: 'imagery', type: 'raster', source: 'imagery' }]
  if (labels) {
    sources.roads = rasterSource('Reference/World_Transportation')
    sources.places = rasterSource('Reference/World_Boundaries_and_Places')
    layers.push({ id: 'roads', type: 'raster', source: 'roads' }, { id: 'places', type: 'raster', source: 'places' })
  }
  return { version: 8, sources, layers }
}

/** What to hand MapLibre for a look. `dark` is the app theme, for "auto". */
export function styleFor(look: MapLook, dark: boolean): string | StyleSpecification {
  switch (look) {
    case 'light':
      return STYLE_LIGHT
    case 'dark':
      return STYLE_DARK
    case 'midnight':
      return STYLE_MIDNIGHT
    case 'satellite':
      return aerialStyle(false)
    case 'hybrid':
      return aerialStyle(true)
    default:
      return dark ? STYLE_DARK : STYLE_LIGHT
  }
}

const KEY = 'gt-map-look'
const EVENT = 'gt-map-look-changed'

function readLook(): MapLook {
  try {
    const saved = window.localStorage.getItem(KEY)
    if (MAP_LOOKS.some((l) => l.id === saved)) return saved as MapLook
  } catch {
    // Storage blocked: just use the default.
  }
  return 'auto'
}

function subscribe(onChange: () => void): () => void {
  window.addEventListener(EVENT, onChange)
  window.addEventListener('storage', onChange)
  return () => {
    window.removeEventListener(EVENT, onChange)
    window.removeEventListener('storage', onChange)
  }
}

/** The chosen look, and a setter that every open map follows. */
export function useMapLook(): [MapLook, (look: MapLook) => void] {
  const look = useSyncExternalStore(subscribe, readLook, () => 'auto' as MapLook)
  const set = useCallback((next: MapLook) => {
    try {
      window.localStorage.setItem(KEY, next)
    } catch {
      // Not saved, but this page still switches.
    }
    window.dispatchEvent(new Event(EVENT))
  }, [])
  return [look, set]
}

/** Start MapLibre's "i" credits folded up; it opens when tapped. */
export function foldAttribution(container: HTMLElement): void {
  container
    .querySelectorAll('.maplibregl-ctrl-attrib.maplibregl-compact-show')
    .forEach((el) => el.classList.remove('maplibregl-compact-show'))
}
