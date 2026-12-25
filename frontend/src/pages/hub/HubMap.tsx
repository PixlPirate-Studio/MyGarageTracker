/**
 * The family map for the website's hub: people as photo/initial markers, an
 * optional drive route with a moving marker (playback), and fitting/focusing.
 * MapLibre + OpenFreeMap (free, no key), loaded on demand.
 */
import { useEffect, useRef, useState, type ReactElement } from 'react'
import type { Map as MapLibreMap, Marker as MapLibreMarker } from 'maplibre-gl'
import maplibreWorkerUrl from 'maplibre-gl/dist/maplibre-gl-worker.mjs?url'
import type { LivePerson } from '../../services/trackingService'
import { withBase } from '../../utils/basePath'
import { initials } from '../../components/maps/markerAppearance'
import { applyPaint, foldAttribution, paintFor, styleFor, useMapLook } from '../../components/maps/mapStyles'

export type LngLat = [number, number]

interface Props {
  people: LivePerson[]
  selectedId: number | null
  /** "here for 3 hr, 31 min" on the selected person. */
  selectedNote?: string | null
  sosIds: Set<number>
  onSelect: (person: LivePerson) => void
  /** A drive to draw, and where the playback marker is on it. */
  route?: LngLat[] | null
  routeAt?: LngLat | null
  /** Bump to zoom out to everyone. */
  fitKey: number
}

function useDark(): boolean {
  const read = () => !document.documentElement.classList.contains('light')
  const [dark, setDark] = useState(read)
  useEffect(() => {
    const o = new MutationObserver(() => setDark(read()))
    o.observe(document.documentElement, { attributes: true, attributeFilter: ['class'] })
    return () => o.disconnect()
  }, [])
  return dark
}

function markerNode(person: LivePerson, selected: boolean, sos: boolean, note: string | null, onClick: () => void): HTMLElement {
  const root = document.createElement('button')
  root.type = 'button'
  root.setAttribute('aria-label', `Open ${person.driver.name}`)
  Object.assign(root.style, { display: 'flex', alignItems: 'center', gap: '8px', background: 'none', border: '0', padding: '0', cursor: 'pointer' })
  root.addEventListener('click', onClick)
  const size = selected ? 56 : 40
  const badge = document.createElement('span')
  Object.assign(badge.style, {
    width: `${size}px`, height: `${size}px`, borderRadius: '50%', overflow: 'hidden', display: 'flex',
    alignItems: 'center', justifyContent: 'center', color: '#fff', fontWeight: '700', fontSize: selected ? '18px' : '14px',
    background: person.driver.marker_color || '#4c84e6', flex: 'none', transition: 'all .25s ease',
    border: `3px solid ${sos ? '#e5484d' : '#fff'}`,
    boxShadow: sos ? '0 0 0 8px rgba(229,72,77,.3)' : '0 3px 10px rgba(0,0,0,.3)',
  })
  if (person.driver.avatar_url) {
    const img = document.createElement('img')
    img.src = withBase(person.driver.avatar_url)
    img.alt = ''
    Object.assign(img.style, { width: '100%', height: '100%', objectFit: 'cover' })
    badge.appendChild(img)
  } else {
    badge.textContent = initials(person.driver.name)
  }
  root.appendChild(badge)
  const tag = document.createElement('span')
  Object.assign(tag.style, {
    background: sos ? '#e5484d' : 'rgba(255,255,255,.96)', color: sos ? '#fff' : '#0f172a', borderRadius: '14px',
    padding: note ? '6px 12px' : '4px 10px', fontSize: '13px', fontWeight: '600', whiteSpace: 'pre-line', lineHeight: '1.25',
    boxShadow: '0 2px 8px rgba(0,0,0,.25)',
  })
  tag.textContent = sos ? 'SOS' : note ?? person.driver.name.split(' ')[0]
  root.appendChild(tag)
  return root
}

export default function HubMap({ people, selectedId, selectedNote, sosIds, onSelect, route, routeAt, fitKey }: Props): ReactElement {
  const dark = useDark()
  const [look] = useMapLook()
  const box = useRef<HTMLDivElement | null>(null)
  const mapRef = useRef<MapLibreMap | null>(null)
  const libRef = useRef<typeof import('maplibre-gl') | null>(null)
  const markers = useRef<MapLibreMarker[]>([])
  const playhead = useRef<MapLibreMarker | null>(null)
  const [ready, setReady] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const onSelectRef = useRef(onSelect)
  onSelectRef.current = onSelect

  // Make the map once.
  useEffect(() => {
    if (!box.current || mapRef.current) return
    let cancelled = false
    void (async () => {
      try {
        const [lib] = await Promise.all([import('maplibre-gl'), import('maplibre-gl/dist/maplibre-gl.css')])
        if (cancelled || !box.current) return
        lib.setWorkerUrl(maplibreWorkerUrl)
        libRef.current = lib
        const map = new lib.Map({ container: box.current, style: styleFor(look, dark), center: [-86.15, 39.77], zoom: 10, attributionControl: { compact: true } })
        map.addControl(new lib.NavigationControl({ showCompass: false }), 'bottom-right')
        map.on('load', () => {
          applyPaint(map, paintFor(look, dark))
          foldAttribution(box.current!)
          setReady(true)
        })
        mapRef.current = map
      } catch {
        setError('The map needs WebGL, which this browser has turned off.')
      }
    })()
    return () => {
      cancelled = true
      mapRef.current?.remove()
      mapRef.current = null
    }
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [])

  // Follow light/dark and the map look.
  useEffect(() => {
    const map = mapRef.current
    if (!map || !ready) return
    map.setStyle(styleFor(look, dark))
    map.once('styledata', () => {
      applyPaint(map, paintFor(look, dark))
      setRouteVersion((v) => v + 1)
    })
  }, [look, dark, ready])
  const [routeVersion, setRouteVersion] = useState(0)

  // People markers.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !ready) return
    markers.current.forEach((m) => m.remove())
    markers.current = people.map((p) => {
      const selected = p.driver.user_id === selectedId
      const el = markerNode(p, selected, sosIds.has(p.driver.user_id), selected ? selectedNote ?? null : null, () => onSelectRef.current(p))
      return new lib.Marker({ element: el, anchor: 'left', offset: [-(selected ? 28 : 20), 0] }).setLngLat([p.longitude, p.latitude]).addTo(map)
    })
  }, [people, selectedId, selectedNote, sosIds, ready])

  // Zoom: to the selected person, or out to everyone.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !ready) return
    const chosen = people.find((p) => p.driver.user_id === selectedId)
    if (chosen && !route) {
      map.flyTo({ center: [chosen.longitude, chosen.latitude], zoom: 15, duration: 900 })
      return
    }
    if (route && route.length > 1) return
    if (people.length === 0) return
    const bounds = new lib.LngLatBounds()
    people.forEach((p) => bounds.extend([p.longitude, p.latitude]))
    map.fitBounds(bounds, { padding: 90, maxZoom: 14, duration: 900 })
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, [selectedId, fitKey, ready, people.length])

  // A drive's route, fitted to view.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !ready || !map.isStyleLoaded()) return
    const id = 'hub-route'
    if (map.getLayer(`${id}-line`)) map.removeLayer(`${id}-line`)
    if (map.getLayer(`${id}-done`)) map.removeLayer(`${id}-done`)
    if (map.getSource(id)) map.removeSource(id)
    if (map.getSource(`${id}-done`)) map.removeSource(`${id}-done`)
    if (!route || route.length < 2) return
    map.addSource(id, { type: 'geojson', data: { type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates: route } } })
    map.addLayer({ id: `${id}-line`, type: 'line', source: id, paint: { 'line-color': '#4c84e6', 'line-width': 6, 'line-opacity': 0.35 }, layout: { 'line-cap': 'round', 'line-join': 'round' } })
    map.addSource(`${id}-done`, { type: 'geojson', data: { type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates: route.slice(0, 1) } } })
    map.addLayer({ id: `${id}-done`, type: 'line', source: `${id}-done`, paint: { 'line-color': '#2f5fc4', 'line-width': 6 }, layout: { 'line-cap': 'round', 'line-join': 'round' } })
    const bounds = new lib.LngLatBounds()
    route.forEach((c) => bounds.extend(c))
    map.fitBounds(bounds, { padding: 80, maxZoom: 16, duration: 800 })
  }, [route, ready, routeVersion])

  // The playback marker, and the part of the route already driven.
  useEffect(() => {
    const map = mapRef.current
    const lib = libRef.current
    if (!map || !lib || !ready) return
    if (!routeAt || !route) {
      playhead.current?.remove()
      playhead.current = null
      return
    }
    if (!playhead.current) {
      const dot = document.createElement('div')
      Object.assign(dot.style, { width: '22px', height: '22px', borderRadius: '50%', background: '#2f5fc4', border: '4px solid #fff', boxShadow: '0 2px 8px rgba(0,0,0,.35)' })
      playhead.current = new lib.Marker({ element: dot }).setLngLat(routeAt).addTo(map)
    } else {
      playhead.current.setLngLat(routeAt)
    }
    const done = map.getSource('hub-route-done') as import('maplibre-gl').GeoJSONSource | undefined
    if (done) {
      let nearest = 0
      let best = Infinity
      route.forEach((c, i) => {
        const d = (c[0] - routeAt[0]) ** 2 + (c[1] - routeAt[1]) ** 2
        if (d < best) { best = d; nearest = i }
      })
      done.setData({ type: 'Feature', properties: {}, geometry: { type: 'LineString', coordinates: [...route.slice(0, nearest + 1), routeAt] } })
    }
  }, [routeAt, route, ready])

  return (
    <div className="relative h-full w-full">
      {/* MapLibre makes its own box position:relative, so it sizes by height
          and width here, inside an absolutely filled wrapper. */}
      <div className="absolute inset-0">
        <div ref={box} className="h-full w-full" />
      </div>
      {error ? <div className="absolute inset-0 flex items-center justify-center p-6 text-center text-text-mute">{error}</div> : null}
    </div>
  )
}
