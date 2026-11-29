/**
 * Live map banner for the dashboard (My Garage Tracker addition).
 *
 * Shows the latest position of every vehicle the user can see, refreshed
 * every 15 seconds. Positions come from phone trackers (Traccar Client or
 * the My Garage Tracker app), LiveLink devices with GPS, or the browser
 * "Share location" test page.
 *
 * Lazy-loaded by the dashboard so Leaflet stays out of the main bundle.
 */
import { useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import { MapContainer, TileLayer, Marker, Tooltip, useMap } from 'react-leaflet'
import L from 'leaflet'
import type { LatLngBoundsExpression } from 'leaflet'
import 'leaflet/dist/leaflet.css'
import './leafletIcons'
import { Maximize2, Navigation, Radio } from 'lucide-react'
import { trackingService, type LivePosition } from '../../services/trackingService'
import { useAccountUnitPreference } from '../../hooks/useUnitPreference'
import { UnitConverter } from '../../utils/units'

const REFRESH_MS = 15_000
/** A point newer than this counts as "live". */
const LIVE_WINDOW_MS = 5 * 60_000
/** Moving faster than this (km/h) counts as driving. */
const DRIVING_KMH = 5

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

const SVG_NS = 'http://www.w3.org/2000/svg'

function markerIcon(p: LivePosition, color: string, driving: boolean, live: boolean): L.DivIcon {
  // Built as DOM nodes (not an HTML string) so nothing here escapes React's
  // text escaping, and styles are set through the camel-cased style API.
  const badge = document.createElement('div')
  Object.assign(badge.style, {
    opacity: live ? '1' : '0.65',
    width: '38px',
    height: '38px',
    borderRadius: '50%',
    background: color,
    border: '3px solid #fff',
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    boxShadow: driving ? `0 0 0 6px ${color}44` : 'none',
  })
  badge.setAttribute('aria-label', p.nickname)
  const svg = document.createElementNS(SVG_NS, 'svg')
  svg.setAttribute('width', '20')
  svg.setAttribute('height', '20')
  svg.setAttribute('viewBox', '0 0 24 24')
  svg.setAttribute('aria-hidden', 'true')
  const path = document.createElementNS(SVG_NS, 'path')
  path.setAttribute('d', iconFor(p.vehicle_type))
  Object.assign(path.style, {
    fill: 'none',
    stroke: '#fff',
    strokeWidth: '2',
    strokeLinecap: 'round',
    strokeLinejoin: 'round',
  })
  svg.appendChild(path)
  badge.appendChild(svg)
  return L.divIcon({
    className: 'mgt-live-marker',
    html: badge,
    iconSize: [38, 38],
    iconAnchor: [19, 19],
    tooltipAnchor: [20, 0],
  })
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

function FitToPositions({ positions, fitKey }: { positions: LivePosition[]; fitKey: number }): null {
  const map = useMap()
  const fitted = useRef(-1)
  useEffect(() => {
    if (positions.length === 0 || fitted.current === fitKey) return
    fitted.current = fitKey
    if (positions.length === 1) {
      map.setView([positions[0].latitude, positions[0].longitude], 14)
      return
    }
    const bounds: LatLngBoundsExpression = positions.map((p) => [p.latitude, p.longitude])
    map.fitBounds(bounds, { padding: [48, 48], maxZoom: 15 })
  }, [map, positions, fitKey])
  return null
}

export default function LiveMapBanner(): ReactElement {
  const navigate = useNavigate()
  const { system } = useAccountUnitPreference()
  const dark = useDarkMode()
  const metric = system === 'metric'
  const [positions, setPositions] = useState<LivePosition[]>([])
  const [missing, setMissing] = useState(0)
  const [loaded, setLoaded] = useState(false)
  const [failed, setFailed] = useState(false)
  const [updatedAt, setUpdatedAt] = useState<number | null>(null)
  const [now, setNow] = useState(() => Date.now())
  const [fitKey, setFitKey] = useState(0)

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

  const colors = useMemo(() => {
    const map = new Map<string, string>()
    ;[...positions]
      .sort((a, b) => a.vin.localeCompare(b.vin))
      .forEach((p, i) => map.set(p.vin, PALETTE[i % PALETTE.length]))
    return map
  }, [positions])

  const liveCount = positions.filter((p) => now - parseUtc(p.timestamp) < LIVE_WINDOW_MS).length

  const formatSpeed = (kmh: number | null): string | null => {
    if (kmh === null || kmh < DRIVING_KMH) return null
    return metric ? `${Math.round(kmh)} km/h` : `${Math.round(kmh / UnitConverter.MILES_TO_KM)} mph`
  }

  if (loaded && positions.length === 0) {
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

  const center: [number, number] = positions.length
    ? [positions[0].latitude, positions[0].longitude]
    : [39.8, -98.6] // middle of the US until the first position arrives

  return (
    <section
      aria-label="Live map"
      className="relative overflow-hidden rounded-xl border border-garage-border bg-garage-surface"
    >
      <MapContainer
        center={center}
        zoom={positions.length ? 13 : 4}
        scrollWheelZoom={false}
        style={{ height: '380px', width: '100%' }}
      >
        {dark ? (
          // Dark street map to match dark mode (CARTO Dark Matter, OpenStreetMap data).
          <TileLayer
            key="dark"
            attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a> contributors &copy; <a href="https://carto.com/attributions">CARTO</a>'
            url="https://{s}.basemaps.cartocdn.com/dark_all/{z}/{x}/{y}{r}.png"
            subdomains="abcd"
            maxZoom={20}
          />
        ) : (
          <TileLayer
            key="light"
            attribution='&copy; <a href="https://www.openstreetmap.org/copyright">OpenStreetMap</a>'
            url="https://tile.openstreetmap.org/{z}/{x}/{y}.png"
          />
        )}
        <FitToPositions positions={positions} fitKey={fitKey} />
        {positions.map((p) => {
          const age = now - parseUtc(p.timestamp)
          const live = age < LIVE_WINDOW_MS
          const speed = live ? formatSpeed(p.speed_kmh) : null
          return (
            <Marker
              key={p.vin}
              position={[p.latitude, p.longitude]}
              icon={markerIcon(p, colors.get(p.vin) ?? PALETTE[0], speed !== null, live)}
              eventHandlers={{
                click: () => navigate(`/vehicles/${p.vin}`),
              }}
            >
              <Tooltip direction="right" permanent opacity={0.95}>
                <span className="font-semibold">{p.nickname}</span>
                {speed ? ` · ${speed}` : ` · ${live ? 'Parked' : timeAgo(age)}`}
              </Tooltip>
            </Marker>
          )
        })}
      </MapContainer>

      <div className="pointer-events-none absolute left-3 top-3 z-[1000] flex items-center gap-2 rounded-full border border-garage-border bg-garage-bg/90 px-3 py-1.5 text-xs text-garage-text">
        <span
          aria-hidden="true"
          className={`h-2 w-2 rounded-full ${liveCount > 0 ? 'bg-success' : 'bg-garage-text-muted'}`}
        />
        <span className="font-semibold">{liveCount > 0 ? 'LIVE' : 'Last known'}</span>
        <span className="text-garage-text-muted">
          {positions.length} {positions.length === 1 ? 'vehicle' : 'vehicles'}
          {updatedAt ? ` · updated ${timeAgo(now - updatedAt)}` : ''}
          {missing > 0 ? ` · ${missing} not reporting` : ''}
        </span>
      </div>

      <div className="absolute right-3 top-3 z-[1000] flex flex-col gap-2">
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
