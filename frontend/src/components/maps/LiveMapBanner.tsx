/**
 * Live map banner for the dashboard (GarageTracker addition).
 *
 * Shows the latest position of every vehicle the user can see, refreshed
 * every 15 seconds. Positions come from phone trackers (Traccar Client or
 * the GarageTracker app), LiveLink devices with GPS, or the browser
 * "Share location" test page.
 *
 * The map is MapLibre GL drawing OpenFreeMap's vector street map (free, no
 * API key) or Esri aerial photos, picked with the buttons under the map.
 * MapLibre is loaded on demand, so it stays out of the main bundle and a
 * browser without WebGL gets a message instead of a broken page.
 */
import { useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { Link, useNavigate } from 'react-router-dom'
import type { Map as MapLibreMap, Marker as MapLibreMarker } from 'maplibre-gl'
import { Focus, Maximize2, Minimize2, Navigation, Radio } from 'lucide-react'
import { useQuery } from '@tanstack/react-query'
import type { LivePerson, LivePosition } from '../../services/trackingService'
import { liveTrackingQuery } from '../../hooks/queries/useLiveTracking'
import { withBase } from '../../utils/basePath'
import { MARKER_COLORS, initials, resolveLook, type MarkerLook } from './markerAppearance'
import { useAccountUnitPreference } from '../../hooks/useUnitPreference'
import { UnitConverter } from '../../utils/units'
// MapLibre runs its tile decoder in a Web Worker. Point it at the bundled
// worker file, or it looks for one next to the main chunk that isn't there.
import maplibreWorkerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'
import { applyPaint, foldAttribution, lookKey, paintFor, styleFor, useMapLook } from './mapStyles'
import MapLookPicker from './MapLookPicker'

/** A point newer than this counts as "live". */
const LIVE_WINDOW_MS = 5 * 60_000
/** Moving faster than this (km/h) counts as driving. */
const DRIVING_KMH = 5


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

/** A person this close to the vehicle they're in is shown as the vehicle only. */
const SAME_SPOT_M = 150

function metersBetween(aLat: number, aLon: number, bLat: number, bLon: number): number {
  const rad = Math.PI / 180
  const dLat = (bLat - aLat) * rad
  const dLon = (bLon - aLon) * rad
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(aLat * rad) * Math.cos(bLat * rad) * Math.sin(dLon / 2) ** 2
  return 2 * 6_371_000 * Math.asin(Math.sqrt(h))
}

/** People always show as themselves: their photo, or their initials. */
function personLook(person: LivePerson, fallbackColor: string): MarkerLook {
  const color = person.driver.marker_color || fallbackColor
  if (person.driver.marker_style === 'custom' && person.driver.marker_image_url) {
    return { kind: 'custom', shape: 'circle', color, imageUrl: person.driver.marker_image_url }
  }
  if (person.driver.avatar_url) return { kind: 'image', shape: 'circle', color, imageUrl: person.driver.avatar_url }
  return { kind: 'initials', shape: 'circle', color, text: initials(person.driver.name) }
}


type MarkerUpdate = (look: MarkerLook, driving: boolean, live: boolean, label: string) => void

/** One marker: a badge (photo, initials, make or vehicle icon, as the driver
 *  chose) with a name label beside it. Built as DOM nodes and filled with
 *  textContent, so a nickname can never inject markup. */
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
    minWidth: '32px',
    height: '32px',
    border: '3px solid #fff',
    display: 'flex',
    alignItems: 'center',
    justifyContent: 'center',
    flex: 'none',
    overflow: 'hidden',
    color: '#fff',
    fontWeight: '700',
    fontSize: '12px',
    letterSpacing: '0.02em',
  })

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
  let lastKey = ''

  return {
    root,
    update: (look, driving, live, label) => {
      const custom = look.kind === 'custom'
      const logo = look.kind === 'logo'
      badge.style.background = custom ? 'transparent' : logo ? '#fff' : look.color
      badge.style.borderColor = custom ? 'transparent' : logo ? look.color : '#fff'
      badge.style.borderRadius = look.shape === 'circle' ? '50%' : '9px'
      badge.style.width = look.kind === 'text' ? 'auto' : '32px'
      badge.style.padding = look.kind === 'text' ? '0 7px' : '0'
      badge.style.opacity = live ? '1' : '0.7'
      badge.style.boxShadow = custom
        ? 'none'
        : driving
          ? `0 0 0 6px ${look.color}55`
          : '0 2px 6px rgba(0,0,0,0.35)'
      const key = `${look.kind}|${look.imageUrl ?? ''}|${look.text ?? ''}|${look.iconUrl ?? ''}`
      if (key !== lastKey) {
        lastKey = key
        badge.replaceChildren()
        if ((look.kind === 'image' || look.kind === 'custom' || look.kind === 'logo') && look.imageUrl) {
          const img = document.createElement('img')
          img.src = withBase(look.imageUrl)
          img.alt = ''
          Object.assign(img.style, {
            width: '100%',
            height: '100%',
            objectFit: look.kind === 'custom' || look.kind === 'logo' ? 'contain' : 'cover',
            padding: look.kind === 'logo' ? '4px' : '0',
            boxSizing: 'border-box',
            filter: look.kind === 'custom' ? 'drop-shadow(0 1px 2px rgba(0,0,0,0.5))' : '',
          })
          badge.appendChild(img)
        } else if (look.kind === 'icon' && look.iconUrl) {
          const img = document.createElement('img')
          img.src = look.iconUrl
          img.alt = ''
          img.setAttribute('aria-hidden', 'true')
          Object.assign(img.style, { width: '20px', height: '20px', objectFit: 'contain' })
          badge.appendChild(img)
        } else {
          badge.textContent = look.text ?? ''
        }
      }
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
  const [look] = useMapLook()
  const [expanded, setExpanded] = useState(false)
  const liveQuery = useQuery(liveTrackingQuery)
  const positions = useMemo<LivePosition[]>(
    () => (Array.isArray(liveQuery.data?.positions) ? liveQuery.data.positions : []),
    [liveQuery.data],
  )
  const allPeople = useMemo<LivePerson[]>(
    () => (Array.isArray(liveQuery.data?.people) ? liveQuery.data.people : []),
    [liveQuery.data],
  )
  // Someone riding in a vehicle that's on the map is already shown by it.
  const people = useMemo(
    () =>
      allPeople.filter((person) => {
        if (!person.in_vin) return true
        const ride = positions.find((v) => v.vin === person.in_vin)
        return !ride || metersBetween(person.latitude, person.longitude, ride.latitude, ride.longitude) > SAME_SPOT_M
      }),
    [allPeople, positions],
  )
  const missing = liveQuery.data?.vehicles_without_location ?? 0
  const loaded = liveQuery.isFetched || liveQuery.isError
  const failed = liveQuery.isError
  const updatedAt = liveQuery.dataUpdatedAt || null
  const [mapError, setMapError] = useState<string | null>(null)
  const [now, setNow] = useState(() => Date.now())
  const [fitKey, setFitKey] = useState(0)
  const [mapReady, setMapReady] = useState(false)

  const containerRef = useRef<HTMLDivElement | null>(null)
  const mapRef = useRef<MapLibreMap | null>(null)
  const libRef = useRef<typeof import('maplibre-gl') | null>(null)
  const markersRef = useRef(new Map<string, { marker: MapLibreMarker; update: MarkerUpdate }>())
  const fittedRef = useRef(-1)
  const styleRef = useRef(styleFor(look, dark))
  const keyRef = useRef(lookKey(look, dark))
  const paintRef = useRef(paintFor(look, dark))
  const navigateRef = useRef(navigate)
  useEffect(() => {
    navigateRef.current = navigate
  }, [navigate])

  useEffect(() => {
    const tick = window.setInterval(() => setNow(Date.now()), 10_000)
    return () => window.clearInterval(tick)
  }, [])

  const hasPositions = positions.length > 0 || people.length > 0
  const points = useMemo(
    () => [
      ...positions.map((p) => [p.longitude, p.latitude] as [number, number]),
      ...people.map((p) => [p.longitude, p.latitude] as [number, number]),
    ],
    [positions, people],
  )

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
          style: styleRef.current,
          center: [-98.6, 39.8],
          zoom: 3,
          attributionControl: { compact: true },
          cooperativeGestures: true,
        })
        map.addControl(new lib.NavigationControl({ showCompass: false }), 'bottom-right')
        mapRef.current = map
        map.on('style.load', () => applyPaint(map, paintRef.current))
        map.on('load', () => {
          foldAttribution(container)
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

  // Swap the map's look when it's changed, or when the theme flips under "Follow theme".
  useEffect(() => {
    const nextKey = lookKey(look, dark)
    if (nextKey === keyRef.current) return
    keyRef.current = nextKey
    styleRef.current = styleFor(look, dark)
    paintRef.current = paintFor(look, dark)
    const map = mapRef.current
    if (!map) return
    map.setStyle(styleRef.current, { diff: false })
    map.once('idle', () => foldAttribution(map.getContainer()))
  }, [look, dark])

  // Full screen: the map fills the window (works on iPhone, where the
  // browser's own full-screen mode isn't offered for maps). Esc closes it.
  useEffect(() => {
    const map = mapRef.current
    if (map) window.requestAnimationFrame(() => map.resize())
    if (!expanded) return
    const onKey = (e: KeyboardEvent): void => {
      if (e.key === 'Escape') setExpanded(false)
    }
    const previous = document.body.style.overflow
    document.body.style.overflow = 'hidden'
    window.addEventListener('keydown', onKey)
    return () => {
      document.body.style.overflow = previous
      window.removeEventListener('keydown', onKey)
    }
  }, [expanded])

  const colors = useMemo(() => {
    const map = new Map<string, string>()
    ;[...positions]
      .sort((a, b) => a.vin.localeCompare(b.vin))
      .forEach((p, i) => map.set(p.vin, MARKER_COLORS[i % MARKER_COLORS.length]))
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
      // "Jared at Home", "Jared · 42 mph", "Jared · Parked": the person first,
      // the vehicle's name only when nobody is linked to it.
      const who = p.driver ? p.driver.name.split(' ')[0] : p.nickname
      const battery = p.phone_battery_pct !== null && p.phone_battery_pct !== undefined ? ` · phone ${Math.round(p.phone_battery_pct)}%` : ''
      const status = speed
        ? ` · ${speed}`
        : p.at_place
          ? ` at ${p.at_place}`
          : ` · ${live ? 'Parked' : timeAgo(age)}`
      const label = `${who}${status}${battery}`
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
      const look = resolveLook({
        driver: p.driver,
        vehicleType: p.vehicle_type,
        vehicleMake: p.make,
        vehiclePhotoUrl: p.vehicle_photo_url,
        fallbackColor: colors.get(p.vin) ?? MARKER_COLORS[0],
      })
      entry.update(look, speed !== null, live, label)
    }
    for (const person of people) {
      const key = `person:${person.driver.user_id}`
      seen.add(key)
      const age = now - parseUtc(person.timestamp)
      const live = age < LIVE_WINDOW_MS
      const speed = live ? formatSpeed(person.speed_kmh) : null
      const status = speed ? ` · ${speed}` : person.at_place ? ` at ${person.at_place}` : ` · ${timeAgo(age)}`
      const battery =
        person.battery_pct !== null && person.battery_pct !== undefined ? ` · phone ${Math.round(person.battery_pct)}%` : ''
      const label = `${person.driver.name.split(' ')[0]}${status}${battery}`
      let entry = markers.get(key)
      if (!entry) {
        const userId = person.driver.user_id
        const el = buildMarkerElement(() => navigateRef.current(`/timeline?user=${userId}`))
        const marker = new lib.Marker({ element: el.root, anchor: 'left', offset: [-19, 0] })
          .setLngLat([person.longitude, person.latitude])
          .addTo(map)
        entry = { marker, update: el.update }
        markers.set(key, entry)
      } else {
        entry.marker.setLngLat([person.longitude, person.latitude])
      }
      const fallback = MARKER_COLORS[(person.driver.user_id + 3) % MARKER_COLORS.length]
      entry.update(personLook(person, fallback), speed !== null, live, label)
    }
    for (const [vin, entry] of markers) {
      if (!seen.has(vin)) {
        entry.marker.remove()
        markers.delete(vin)
      }
    }
  }, [positions, people, colors, now, mapReady, metric])

  // Frame the vehicles on first load and whenever "Fit all" is pressed.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !mapReady || points.length === 0 || fittedRef.current === fitKey) return
    fittedRef.current = fitKey
    if (points.length === 1) {
      map.easeTo({ center: points[0], zoom: 14 })
      return
    }
    const bounds = new lib.LngLatBounds()
    points.forEach((point) => bounds.extend(point))
    map.fitBounds(bounds, { padding: 64, maxZoom: 15 })
  }, [points, fitKey, mapReady])

  const liveCount = [...positions, ...people].filter((p) => now - parseUtc(p.timestamp) < LIVE_WINDOW_MS).length
  const summary = [
    positions.length > 0 ? `${positions.length} ${positions.length === 1 ? 'vehicle' : 'vehicles'}` : null,
    people.length > 0 ? `${people.length} ${people.length === 1 ? 'person' : 'people'}` : null,
  ]
    .filter(Boolean)
    .join(' · ')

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
              : 'No locations yet. Set up your phone under My driver profile → My phone (free Traccar Client app), add a tracker to a vehicle under Edit → Phone trackers, or use Share Location in this browser to test.'}
          </p>
        </div>
        <Link to="/track" className="btn btn-secondary rounded-lg whitespace-nowrap">
          Share location
        </Link>
      </section>
    )
  }

  return (
    <div className={expanded ? 'fixed inset-0 z-[60] flex flex-col bg-garage-bg' : 'space-y-2'}>
    <section
      aria-label="Live map"
      className={`relative overflow-hidden bg-garage-surface ${
        expanded ? 'flex-1' : 'rounded-xl border border-garage-border'
      }`}
    >
      <div ref={containerRef} style={{ height: expanded ? '100%' : '380px', width: '100%' }} />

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
          {summary}
          {updatedAt ? ` · updated ${timeAgo(now - updatedAt)}` : ''}
          {missing > 0 ? ` · ${missing} not reporting` : ''}
        </span>
      </div>

      <div className="absolute right-3 top-3 z-10 flex flex-col gap-2">
        <button
          type="button"
          onClick={() => setExpanded((v) => !v)}
          aria-label={expanded ? 'Exit full screen' : 'Full screen map'}
          title={expanded ? 'Exit full screen' : 'Full screen map'}
          className="flex h-9 w-9 items-center justify-center rounded-lg border border-garage-border bg-garage-bg/90 text-garage-text hover:bg-garage-surface"
        >
          {expanded ? (
            <Minimize2 aria-hidden="true" className="h-4 w-4" />
          ) : (
            <Maximize2 aria-hidden="true" className="h-4 w-4" />
          )}
        </button>
        <button
          type="button"
          onClick={() => setFitKey((k) => k + 1)}
          aria-label="Show everyone"
          title="Show everyone"
          className="flex h-9 w-9 items-center justify-center rounded-lg border border-garage-border bg-garage-bg/90 text-garage-text hover:bg-garage-surface"
        >
          <Focus aria-hidden="true" className="h-4 w-4" />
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
    <MapLookPicker className={expanded ? 'justify-center p-3' : ''} />
    </div>
  )
}
