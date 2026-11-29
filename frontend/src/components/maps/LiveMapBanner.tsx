/**
 * Live map banner for the dashboard (My Garage Tracker addition).
 *
 * Shows the latest position of every vehicle the user can see, refreshed
 * every 15 seconds. Positions come from phone trackers (Traccar Client or
 * the My Garage Tracker app), LiveLink devices with GPS, or the browser
 * "Share location" test page.
 *
 * The map is MapLibre GL drawing OpenFreeMap's vector street map: free, no
 * API key, no usage limits. "Liberty" in light mode, "Dark" in dark mode.
 * MapLibre is loaded on demand, so it stays out of the main bundle and a
 * browser without WebGL gets a message instead of a broken page.
 */
import { useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import type { Map as MapLibreMap, Marker as MapLibreMarker } from 'maplibre-gl'
import { Maximize2, Navigation, Radio } from 'lucide-react'
import { trackingService, type LivePosition } from '../../services/trackingService'
import { useAccountUnitPreference } from '../../hooks/useUnitPreference'
import { UnitConverter } from '../../utils/units'
// MapLibre runs its tile decoder in a Web Worker. Point it at the bundled
// worker file, or it looks for one next to the main chunk that isn't there.
import maplibreWorkerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'

const REFRESH_MS = 15_000
/** A point newer than this counts as "live". */
const LIVE_WINDOW_MS = 5 * 60_000
/** Moving faster than this (km/h) counts as driving. */
const DRIVING_KMH = 5

const STYLE_LIGHT = 'https://tiles.openfreemap.org/styles/liberty'
const STYLE_DARK = 'https://tiles.openfreemap.org/styles/dark'

// Marker colours are data-encoding (which vehicle is which), not UI semantics.
const PALETTE = ['#3b82f6', '#f59e0b', '#10b981', '#a855f7', '#ef4444', '#06b6d4', '#ec4899', '#84cc16']

const ICON_PATHS: Record<string, string> = {
  truck: 'M2 16V8h11v8M13 11h5l3 3v2h-8M6 18a1.5 1.5 0 1 0 0-.1M17 18a1.5 1.5 0 1 0 0-.1',
  motorcycle: 'M5 17a3 3 0 1 0 0-.1M19 17a3 3 0 1 0 0-.1M5 17l5-6h5l4 6M13 7h3',
  suv: 'M2 16v-4l2-5h13l4 5v4H2zM6 16v2M17 16v2M8 7v5M14 7v5',
  car: 'M3 16v-3l2-5h14l2 5v3H3zM7 16v2M17 16v2',
}

function iconFor(vehicleType: string | null): string {
  const type = (vehicleType ?? '').toLowerCase()
  if (type.includes('truck')) return ICON_PATHS.truck
  if (type.includes('motor')) return ICON_PATHS.motorcycle
  if (type.includes('suv') || type.includes('van')) return ICON_PATHS.suv
  return ICON_PATHS.car
}

function parseUtc(ts: string): number {
  // The API sends naive UTC timestamps.
  return Date.parse(/[zZ]|[+-]\d\d:?\d\d$/.test(ts) ? ts : `${ts}Z`)
}

function timeAgo(ms: number): string {
  const seconds = Math.max(0, Math.round(ms / 1000))
  if (seconds < 60) return 'just now'
  const minutes = Math.round(seconds / 60)
  if (minutes < 60) return `${minutes} min ago`
  const hours = Math.round(minutes / 60)
  if (hours < 48) return `${hours} h ago`
  return `${Math.round(hours / 24)} days ago`
}

/** Follows the app theme (the `light` class on <html>), dark by default. */
function useDarkMode(): boolean {
  const read = (): boolean => !document.documentElement.classList.contains('light')
  const [dark, setDark] = useState(read)
  useEffect(() => {
    const observer = new MutationObserver(() => setDark(read()))
    observer.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] })
    return () => observer.disconnect()
  }, [])
  return dark
}

const SVG_NS = 'http://www.w3.org/2000/svg'

type MarkerUpdate = (p: LivePosition, color: string, driving: boolean, live: boolean, label: string) => void

/** One marker: a round vehicle badge with a name label beside it. Built as
 *  DOM nodes and filled with textContent, so a nickname can never inject markup. */
function buildMarkerElement(onClick: () => void): { root: HTMLButtonElement; update: MarkerUpdate } {
  const root = document.createElement('button')
  root.type = 'button'
  Object.assign(root.style, {
    display: 'flex',
    alignItems: 'center',
    gap: '6px',
    background: 'none',
    border: '0',
    padding: '0',
    cursor: 'pointer',
  })
  root.addEventListener('click', onClick)

  const badge = document.createElement('span')
  Object.assign(badge.style, {
    // 32px plus a 3px white ring each side: 38px across.
    width: '32px',
    height: '32px',
    borderRadius: '50%',
    border: '3px solid #fff',
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    flex: 'none',
  })
  const svg = document.createElementNS(SVG_NS, 'svg')
  svg.setAttribute('width', '20')
  svg.setAttribute('height', '20')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.setAttribute('aria-hidden', 'true')
  const path = document.createElementNS(SVG_NS, 'path')
  Object.assign(path.style, {
    fill: 'none',
    stroke: '#fff',
    strokeWidth: '2',
    strokeLinecap: 'round',
    strokeLinejoin: 'round',
  })
  svg.appendChild(path)
  badge.appendChild(svg)

  const tag = document.createElement('span')
  Object.assign(tag.style, {
    background: 'rgba(17, 19, 24, 0.92)',
    color: '#f4f4f5',
    border: '1px solid rgba(255,255,255,0.12)',
    borderRadius: '8px',
    padding: '4px 8px',
    fontSize: '12px',
    fontWeight: '600',
    whiteSpace: 'nowrap',
    boxShadow: '0 2px 6px rgba(0,0,0,0.35)',
  })

  root.append(badge, tag)

  return {
    root,
    update: (p, color, driving, live, label) => {
      badge.style.background = color
      badge.style.opacity = live ? '1' : '0.7'
      badge.style.boxShadow = driving ? `0 0 0 6px ${color}55` : '0 2px 6px rgba(0,0,0,0.35)'
      path.setAttribute('d', iconFor(p.vehicle_type))
      tag.textContent = label
      root.setAttribute('aria-label', `Open ${label}`)
    },
  }
}

export default function LiveMapBanner(): ReactElement {
  const navigate = useNavigate()
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const dark = useDarkMode()
  const [positions, setPositions] = useState<LivePosition[]>([])
  const [missing, setMissing] = useState(0)
  const [loaded, setLoaded] = useState(false)
  const [failed, setFailed] = useState(false)
  const [mapError, setMapError] = useState<string | null>(null)
  const [updatedAt, setUpdatedAt] = useState<number | null>(null)
  const [now, setNow] = useState(() => Date.now())
  const [fitKey, setFitKey] = useState(0)
  const [mapReady, setMapReady] = useState(false)

  const containerRef = useRef<HTMLDivElement | null>(null)
  const mapRef = useRef<MapLibreMap | null>(null)
  const libRef = useRef<typeof import('maplibre-gl') | null>(null)
  const markersRef = useRef(new Map<string, { marker: MapLibreMarker; update: MarkerUpdate }>())
  const fittedRef = useRef(-1)
  const darkRef = useRef(dark)
  const navigateRef = useRef(navigate)
  useEffect(() => {
    navigateRef.current = navigate
  }, [navigate])

  // Positions, polled while the tab is visible.
  useEffect(() => {
    let cancelled = false
    const load = async (): Promise<void> => {
      try {
        const data = await trackingService.getLive()
        if (cancelled) return
        setPositions(Array.isArray(data?.positions) ? data.positions : [])
        setMissing(data?.vehicles_without_location ?? 0)
        setUpdatedAt(Date.now())
        setFailed(false)
      } catch {
        if (!cancelled) setFailed(true)
      } finally {
        if (!cancelled) setLoaded(true)
      }
    }
    void load()
    const timer = window.setInterval(() => {
      if (document.visibilityState === 'visible') void load()
    }, REFRESH_MS)
    const tick = window.setInterval(() => setNow(Date.now()), 10_000)
    return () => {
      cancelled = true
      window.clearInterval(timer)
      window.clearInterval(tick)
    }
  }, [])

  const hasPositions = positions.length > 0

  // Create the map once there is something to show.
  useEffect(() => {
    if (!hasPositions || mapRef.current || !containerRef.current) return
    let cancelled = false
    const container = containerRef.current
    void (async () => {
      try {
        const [lib] = await Promise.all([import('maplibre-gl'), import('maplibre-gl/dist/maplibre-gl.css')])
        if (cancelled) return
        lib.setWorkerUrl(maplibreWorkerUrl)
        libRef.current = lib
        const map = new lib.Map({
          container,
          style: darkRef.current ? STYLE_DARK : STYLE_LIGHT,
          center: [-98.6, 39.8],
          zoom: 3,
          attributionControl: { compact: true },
          cooperativeGestures: true,
        })
        map.addControl(new lib.NavigationControl({ showCompass: false }), 'bottom-right')
        mapRef.current = map
        map.on('load', () => {
          if (!cancelled) setMapReady(true)
        })
      } catch (err) {
        console.error('Live map failed to start:', err)
        if (!cancelled) setMapError('This browser cannot show the map (WebGL is unavailable).')
      }
    })()
    return () => {
      cancelled = true
    }
  }, [hasPositions])

  // Tear the map down with the component.
  useEffect(() => {
    const markers = markersRef.current
    return () => {
      markers.forEach(({ marker }) => marker.remove())
      markers.clear()
      mapRef.current?.remove()
      mapRef.current = null
    }
  }, [])

  // Swap the light/dark street style when the theme changes.
  useEffect(() => {
    if (darkRef.current === dark) return
    darkRef.current = dark
    mapRef.current?.setStyle(dark ? STYLE_DARK : STYLE_LIGHT)
  }, [dark])

  const colors = useMemo(() => {
    const map = new Map<string, string>()
    ;[...positions]
      .sort((a, b) => a.vin.localeCompare(b.vin))
      .forEach((p, i) => map.set(p.vin, PALETTE[i % PALETTE.length]))
    return map
  }, [positions])

  // Keep the markers in step with the positions.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !mapReady) return
    const formatSpeed = (kmh: number | null): string | null => {
      if (kmh === null || kmh < DRIVING_KMH) return null
      return metric ? `${Math.round(kmh)} km/h` : `${Math.round(kmh / UnitConverter.MILES_TO_KM)} mph`
    }
    const markers = markersRef.current
    const seen = new Set<string>()
    for (const p of positions) {
      seen.add(p.vin)
      const age = now - parseUtc(p.timestamp)
      const live = age < LIVE_WINDOW_MS
      const speed = live ? formatSpeed(p.speed_kmh) : null
      const label = `${p.nickname} · ${speed ?? (live ? 'Parked' : timeAgo(age))}`
      let entry = markers.get(p.vin)
      if (!entry) {
        const vin = p.vin
        const el = buildMarkerElement(() => navigateRef.current(`/vehicles/${vin}`))
        const marker = new lib.Marker({ element: el.root, anchor: 'left', offset: [-19, 0] })
          .setLngLat([p.longitude, p.latitude])
          .addTo(map)
        entry = { marker, update: el.update }
        markers.set(p.vin, entry)
      } else {
        entry.marker.setLngLat([p.longitude, p.latitude])
      }
      entry.update(p, colors.get(p.vin) ?? PALETTE[0], speed !== null, live, label)
    }
    for (const [vin, entry] of markers) {
      if (!seen.has(vin)) {
        entry.marker.remove()
        markers.delete(vin)
      }
    }
  }, [positions, colors, now, mapReady, metric])

  // Frame the vehicles on first load and whenever "Fit all" is pressed.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !mapReady || positions.length === 0 || fittedRef.current === fitKey) return
    fittedRef.current = fitKey
    if (positions.length === 1) {
      map.easeTo({ center: [positions[0].longitude, positions[0].latitude], zoom: 14 })
      return
    }
    const bounds = new lib.LngLatBounds()
    positions.forEach((p) => bounds.extend([p.longitude, p.latitude]))
    map.fitBounds(bounds, { padding: 64, maxZoom: 15 })
  }, [positions, fitKey, mapReady])

  const liveCount = positions.filter((p) => now - parseUtc(p.timestamp) < LIVE_WINDOW_MS).length

  if (loaded && !hasPositions) {
    return (
      <section
        aria-label="Live map"
        className="flex flex-col items-start gap-3 rounded-xl border border-dashed border-garage-border bg-garage-surface p-6 sm:flex-row sm:items-center"
      >
        <Radio aria-hidden="true" className="h-8 w-8 flex-shrink-0 text-(--accent-fg)" />
        <div className="flex-1">
          <h2 className="text-base font-semibold text-garage-text">Live map</h2>
          <p className="text-sm text-garage-text-muted">
            {failed
              ? 'Could not load vehicle locations. It will retry automatically.'
              : 'No vehicle locations yet. Open a vehicle, choose Edit, then Phone trackers to connect the free Traccar Client app, or use Share Location in this browser to test.'}
          </p>
        </div>
        <Link to="/track" className="btn btn-secondary rounded-lg whitespace-nowrap">
          Share location
        </Link>
      </section>
    )
  }

  return (
    <section
      aria-label="Live map"
      className="relative overflow-hidden rounded-xl border border-garage-border bg-garage-surface"
    >
      <div ref={containerRef} style={{ height: '380px', width: '100%' }} />

      {mapError && (
        <p className="absolute inset-0 flex items-center justify-center p-6 text-center text-sm text-garage-text-muted">
          {mapError}
        </p>
      )}

      <div className="pointer-events-none absolute left-3 top-3 z-10 flex max-w-[calc(100%-4.5rem)] items-center gap-2 rounded-full border border-garage-border bg-garage-bg/90 px-3 py-1.5 text-xs text-garage-text">
        <span
          aria-hidden="true"
          className={`h-2 w-2 flex-shrink-0 rounded-full ${liveCount > 0 ? 'bg-success' : 'bg-garage-text-muted'}`}
        />
        <span className="font-semibold">{liveCount > 0 ? 'LIVE' : 'Last known'}</span>
        <span className="truncate text-garage-text-muted">
          {positions.length} {positions.length === 1 ? 'vehicle' : 'vehicles'}
          {updatedAt ? ` · updated ${timeAgo(now - updatedAt)}` : ''}
          {missing > 0 ? ` · ${missing} not reporting` : ''}
        </span>
      </div>

      <div className="absolute right-3 top-3 z-10 flex flex-col gap-2">
        <button
          type="button"
          onClick={() => setFitKey((k) => k + 1)}
          aria-label="Fit all vehicles"
          title="Fit all vehicles"
          className="flex h-9 w-9 items-center justify-center rounded-lg border border-garage-border bg-garage-bg/90 text-garage-text hover:bg-garage-surface"
        >
          <Maximize2 aria-hidden="true" className="h-4 w-4" />
        </button>
        <Link
          to="/track"
          aria-label="Share this browser's location"
          title="Share this browser's location"
          className="flex h-9 w-9 items-center justify-center rounded-lg border border-garage-border bg-garage-bg/90 text-garage-text hover:bg-garage-surface"
        >
          <Navigation aria-hidden="true" className="h-4 w-4" />
        </Link>
      </div>
    </section>
  )
}
