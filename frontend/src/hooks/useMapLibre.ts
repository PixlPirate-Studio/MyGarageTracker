/**
 * A MapLibre street map in a div (GarageTracker): OpenFreeMap's free vector
 * map (or aerial photos), in the look picked under any map. Loaded on demand, so pages
 * without a map never download it. Used by the Places and Timeline pages.
 */
import { useEffect, useRef, useState, type RefObject } from 'react'
import type { Map as MapLibreMap } from 'maplibre-gl'
import maplibreWorkerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'
import { applyPaint, foldAttribution, lookKey, paintFor, styleFor, useMapLook } from '../components/maps/mapStyles'

export type MapLib = typeof import('maplibre-gl')

/** Follows the app theme (the `light` class on <html>), dark by default. */
export function useDarkMode(): boolean {
  const read = (): boolean => !document.documentElement.classList.contains('light')
  const [dark, setDark] = useState(read)
  useEffect(() => {
    const observer = new MutationObserver(() => setDark(read()))
    observer.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] })
    return () => observer.disconnect()
  }, [])
  return dark
}

export interface MapHandle {
  map: MapLibreMap | null
  lib: MapLib | null
  /** True once the style has loaded; bumps again after a light/dark swap. */
  styleVersion: number
  error: string | null
}

export function useMapLibre(
  container: RefObject<HTMLDivElement | null>,
  options: { center?: [number, number]; zoom?: number } = {},
): MapHandle {
  const dark = useDarkMode()
  const [look] = useMapLook()
  const [handle, setHandle] = useState<MapHandle>({ map: null, lib: null, styleVersion: 0, error: null })
  const mapRef = useRef<MapLibreMap | null>(null)
  const styleRef = useRef(styleFor(look, dark))
  const keyRef = useRef(lookKey(look, dark))
  const paintRef = useRef(paintFor(look, dark))
  const optionsRef = useRef(options)

  useEffect(() => {
    let cancelled = false
    const el = container.current
    if (!el) return
    void (async () => {
      try {
        const [lib] = await Promise.all([import('maplibre-gl'), import('maplibre-gl/dist/maplibre-gl.css')])
        if (cancelled) return
        lib.setWorkerUrl(maplibreWorkerUrl)
        const map = new lib.Map({
          container: el,
          style: styleRef.current,
          center: optionsRef.current.center ?? [-86.15, 39.77],
          zoom: optionsRef.current.zoom ?? 10,
          attributionControl: { compact: true },
        })
        map.addControl(new lib.NavigationControl({ showCompass: false }), 'bottom-right')
        mapRef.current = map
        map.once('load', () => foldAttribution(el))
        map.on('style.load', () => {
          // Repaint first, so page layers added after this sit on the finished map.
          applyPaint(map, paintRef.current)
          if (!cancelled) setHandle((h) => ({ ...h, map, lib, styleVersion: h.styleVersion + 1 }))
        })
      } catch (err) {
        console.error('Map failed to start:', err)
        if (!cancelled) {
          setHandle((h) => ({ ...h, error: 'This browser cannot show the map (WebGL is unavailable).' }))
        }
      }
    })()
    return () => {
      cancelled = true
      mapRef.current?.remove()
      mapRef.current = null
    }
  }, [container])

  useEffect(() => {
    const nextKey = lookKey(look, dark)
    if (nextKey === keyRef.current) return
    keyRef.current = nextKey
    styleRef.current = styleFor(look, dark)
    paintRef.current = paintFor(look, dark)
    const map = mapRef.current
    if (!map) return
    // A full reload, so the repaint starts from the original road widths.
    map.setStyle(styleRef.current, { diff: false })
    map.once('idle', () => foldAttribution(map.getContainer()))
  }, [look, dark])

  return handle
}

/** A ring of points around a centre, as a GeoJSON polygon, for drawing a radius. */
export function circlePolygon(lng: number, lat: number, radiusM: number, steps = 64): GeoJSON.Polygon {
  const coords: [number, number][] = []
  const dLat = radiusM / 111_320
  const dLng = radiusM / (111_320 * Math.cos((lat * Math.PI) / 180))
  for (let i = 0; i <= steps; i++) {
    const t = (i / steps) * 2 * Math.PI
    coords.push([lng + dLng * Math.cos(t), lat + dLat * Math.sin(t)])
  }
  return { type: 'Polygon', coordinates: [coords] }
}
