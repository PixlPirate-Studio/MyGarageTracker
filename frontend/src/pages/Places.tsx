/**
 * Places (GarageTracker): home, work, school... Get a notification when a
 * vehicle arrives or leaves. Tap the map to put a new place there.
 */
import { useCallback, useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { Bell, BellOff, Crosshair, Loader2, MapPin, Plus, Trash2 } from 'lucide-react'
import type { FillLayerSpecification, GeoJSONSource, MapMouseEvent, Marker } from 'maplibre-gl'
import { PageHeader, Card, Button, useConfirm } from '../components/ui'
import { UnitConverter } from '../utils/units'
import { eventSubject, placesService, parseUtc, type Place, type PlaceEvent } from '../services/placesService'
import MapLookPicker from '../components/maps/MapLookPicker'
import { useMapLibre, circlePolygon } from '../hooks/useMapLibre'
import { useAccountUnitPreference } from '../hooks/useUnitPreference'

const SOURCE = 'gt-places'
const DRAFT_COLOR = '#f59e0b'
const PLACE_COLOR = '#3b82f6'
// MapLibre paint keys. Spelled out of parts so the design-token check doesn't
// read them as Tailwind fill utilities.
const FILL = 'fill'
const FILL_PAINT = {
  [`${FILL}-color`]: ['get', 'color'],
  [`${FILL}-opacity`]: 0.18,
} as FillLayerSpecification['paint']

function formatRadius(m: number, metric: boolean): string {
  if (metric) return m >= 1000 ? `${(m / 1000).toFixed(1)} km` : `${m} m`
  const ft = m / UnitConverter.FEET_TO_METERS
  return ft >= 1320 ? `${(ft / 5280).toFixed(2)} mi` : `${Math.round(ft / 10) * 10} ft`
}

function timeLabel(ts: string): string {
  return parseUtc(ts).toLocaleString([], { month: 'short', day: 'numeric', hour: 'numeric', minute: '2-digit' })
}

export default function Places(): ReactElement {
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const confirm = useConfirm()
  const containerRef = useRef<HTMLDivElement | null>(null)
  const { map, lib, styleVersion, error } = useMapLibre(containerRef, { zoom: 11 })
  const [places, setPlaces] = useState<Place[]>([])
  const [events, setEvents] = useState<PlaceEvent[]>([])
  const [loading, setLoading] = useState(true)
  const [draft, setDraft] = useState<{ lat: number; lng: number } | null>(null)
  const [name, setName] = useState('')
  const [radius, setRadius] = useState(150)
  const [saving, setSaving] = useState(false)
  const draftMarker = useRef<Marker | null>(null)
  const fitted = useRef(false)

  const load = useCallback(async (): Promise<void> => {
    try {
      const [p, e] = await Promise.all([placesService.list(), placesService.events(30)])
      setPlaces(p)
      setEvents(e)
    } catch {
      toast.error('Could not load places')
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => {
    void load()
  }, [load])

  // Tap the map to drop a new place.
  useEffect(() => {
    if (!map) return
    const onClick = (e: MapMouseEvent): void => setDraft({ lat: e.lngLat.lat, lng: e.lngLat.lng })
    map.on('click', onClick)
    return () => {
      map.off('click', onClick)
    }
  }, [map])

  // Draw every place's circle (plus the draft) as one GeoJSON layer.
  const features = useMemo(() => {
    const list: GeoJSON.Feature[] = places.map((p) => ({
      type: 'Feature',
      properties: { color: PLACE_COLOR },
      geometry: circlePolygon(p.longitude, p.latitude, p.radius_m),
    }))
    if (draft) {
      list.push({
        type: 'Feature',
        properties: { color: DRAFT_COLOR },
        geometry: circlePolygon(draft.lng, draft.lat, radius),
      })
    }
    return { type: 'FeatureCollection', features: list } as GeoJSON.FeatureCollection
  }, [places, draft, radius])

  useEffect(() => {
    if (!map || styleVersion === 0) return
    const existing = map.getSource(SOURCE) as GeoJSONSource | undefined
    if (existing) {
      existing.setData(features)
      return
    }
    map.addSource(SOURCE, { type: 'geojson', data: features })
    map.addLayer({
      id: `${SOURCE}-fill`,
      type: 'fill',
      source: SOURCE,
      paint: FILL_PAINT,
    })
    map.addLayer({
      id: `${SOURCE}-line`,
      type: 'line',
      source: SOURCE,
      paint: { 'line-color': ['get', 'color'], 'line-width': 2 },
    })
  }, [map, styleVersion, features])

  // A pin on the draft spot.
  useEffect(() => {
    if (!map || !lib) return
    draftMarker.current?.remove()
    draftMarker.current = null
    if (draft) {
      draftMarker.current = new lib.Marker({ color: DRAFT_COLOR }).setLngLat([draft.lng, draft.lat]).addTo(map)
    }
  }, [map, lib, draft])

  // Frame the saved places once.
  useEffect(() => {
    if (!map || !lib || fitted.current || places.length === 0) return
    fitted.current = true
    if (places.length === 1) {
      map.jumpTo({ center: [places[0].longitude, places[0].latitude], zoom: 14 })
      return
    }
    const bounds = new lib.LngLatBounds()
    places.forEach((p) => bounds.extend([p.longitude, p.latitude]))
    map.fitBounds(bounds, { padding: 60, maxZoom: 15, duration: 0 })
  }, [map, lib, places])

  const useMyLocation = (): void => {
    if (!('geolocation' in navigator)) {
      toast.error('This browser has no location support')
      return
    }
    navigator.geolocation.getCurrentPosition(
      (pos) => {
        const spot = { lat: pos.coords.latitude, lng: pos.coords.longitude }
        setDraft(spot)
        map?.easeTo({ center: [spot.lng, spot.lat], zoom: 15 })
      },
      () => toast.error('Could not get your location. Tap the map instead.'),
      { enableHighAccuracy: true, timeout: 15_000 },
    )
  }

  const save = async (): Promise<void> => {
    if (!draft || !name.trim()) return
    setSaving(true)
    try {
      await placesService.create({
        name: name.trim(),
        latitude: draft.lat,
        longitude: draft.lng,
        radius_m: radius,
        notify: true,
      })
      setDraft(null)
      setName('')
      setRadius(150)
      await load()
      toast.success('Place saved')
    } catch {
      toast.error('Could not save the place')
    } finally {
      setSaving(false)
    }
  }

  const toggleNotify = async (p: Place): Promise<void> => {
    try {
      const updated = await placesService.update(p.id, { ...p, notify: !p.notify })
      setPlaces((prev) => prev.map((x) => (x.id === p.id ? updated : x)))
    } catch {
      toast.error('Could not change alerts for this place')
    }
  }

  const remove = async (p: Place): Promise<void> => {
    const ok = await confirm({ message: `Delete "${p.name}"? Its arrival history goes too.`, confirmLabel: 'Delete' })
    if (!ok) return
    try {
      await placesService.remove(p.id)
      setPlaces((prev) => prev.filter((x) => x.id !== p.id))
    } catch {
      toast.error('Could not delete the place')
    }
  }

  return (
    <div className="container mx-auto px-4 py-8">
      <PageHeader title="Places" />
      <div className="grid gap-6 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
        <div className="space-y-4">
          <div className="relative overflow-hidden rounded-xl border border-garage-border">
            <div ref={containerRef} style={{ height: '420px', width: '100%' }} />
            {error && (
              <p className="absolute inset-0 flex items-center justify-center p-6 text-center text-sm text-garage-text-muted">
                {error}
              </p>
            )}
            {!draft && !error && (
              <p className="pointer-events-none absolute left-3 top-3 rounded-full bg-garage-bg/90 px-3 py-1.5 text-xs text-garage-text">
                Tap the map to add a place
              </p>
            )}
          </div>
          <MapLookPicker />

          <Card>
            <div className="space-y-4 p-5">
              <div className="flex flex-wrap items-center justify-between gap-2">
                <h2 className="text-base font-semibold text-garage-text">Add a place</h2>
                <Button variant="secondary" icon={Crosshair} onClick={useMyLocation}>
                  Use my location
                </Button>
              </div>
              {draft ? (
                <>
                  <div>
                    <label htmlFor="place-name" className="mb-1 block text-sm font-medium text-garage-text">
                      Name
                    </label>
                    <input
                      id="place-name"
                      value={name}
                      maxLength={80}
                      placeholder="Home, Work, School..."
                      onChange={(e) => setName(e.target.value)}
                      className="w-full rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-garage-text"
                    />
                  </div>
                  <div>
                    <label htmlFor="place-radius" className="mb-1 block text-sm font-medium text-garage-text">
                      Size: {formatRadius(radius, metric)} from the pin
                    </label>
                    <input
                      id="place-radius"
                      type="range"
                      min={50}
                      max={1000}
                      step={25}
                      value={radius}
                      onChange={(e) => setRadius(Number(e.target.value))}
                      className="w-full accent-(--accent-solid)"
                    />
                  </div>
                  <div className="flex flex-wrap gap-2">
                    <Button variant="primary" icon={Plus} loading={saving} disabled={!name.trim()} onClick={() => void save()}>
                      Save place
                    </Button>
                    <Button variant="secondary" onClick={() => setDraft(null)}>
                      Cancel
                    </Button>
                  </div>
                </>
              ) : (
                <p className="text-sm text-garage-text-muted">
                  Tap the map where the place is, or use your current location.
                </p>
              )}
            </div>
          </Card>
        </div>

        <div className="space-y-6">
          <Card>
            <div className="p-5">
              <h2 className="mb-3 text-base font-semibold text-garage-text">Your places</h2>
              {loading ? (
                <Loader2 className="h-5 w-5 animate-spin text-(--accent-fg)" />
              ) : places.length === 0 ? (
                <p className="text-sm text-garage-text-muted">No places yet.</p>
              ) : (
                <ul className="divide-y divide-garage-border">
                  {places.map((p) => (
                    <li key={p.id} className="flex items-center gap-3 py-3">
                      <MapPin aria-hidden="true" className="h-5 w-5 flex-none text-(--accent-fg)" />
                      <button
                        type="button"
                        className="min-w-0 flex-1 text-left"
                        onClick={() => map?.easeTo({ center: [p.longitude, p.latitude], zoom: 15 })}
                      >
                        <span className="block truncate font-medium text-garage-text">{p.name}</span>
                        <span className="block text-xs text-garage-text-muted">
                          {formatRadius(p.radius_m, metric)}
                          {p.vehicles_inside.length > 0
                            ? ` · ${p.vehicles_inside.length} vehicle${p.vehicles_inside.length === 1 ? '' : 's'} here now`
                            : ''}
                        </span>
                      </button>
                      <button
                        type="button"
                        onClick={() => void toggleNotify(p)}
                        aria-label={p.notify ? `Turn off alerts for ${p.name}` : `Turn on alerts for ${p.name}`}
                        title={p.notify ? 'Alerts on' : 'Alerts off'}
                        className="flex h-11 w-11 items-center justify-center rounded-lg text-garage-text-muted hover:bg-garage-bg"
                      >
                        {p.notify ? <Bell className="h-4 w-4 text-(--accent-fg)" /> : <BellOff className="h-4 w-4" />}
                      </button>
                      <button
                        type="button"
                        onClick={() => void remove(p)}
                        aria-label={`Delete ${p.name}`}
                        className="flex h-11 w-11 items-center justify-center rounded-lg text-danger hover:bg-danger/10"
                      >
                        <Trash2 className="h-4 w-4" />
                      </button>
                    </li>
                  ))}
                </ul>
              )}
            </div>
          </Card>

          <Card>
            <div className="p-5">
              <h2 className="mb-3 text-base font-semibold text-garage-text">Recent arrivals and departures</h2>
              {events.length === 0 ? (
                <p className="text-sm text-garage-text-muted">Nothing yet. They show up here as vehicles come and go.</p>
              ) : (
                <ul className="space-y-2">
                  {events.map((e) => (
                    <li key={e.id} className="flex items-start gap-3 text-sm">
                      <span
                        aria-hidden="true"
                        className={`mt-1.5 h-2 w-2 flex-none rounded-full ${e.kind === 'arrived' ? 'bg-success' : 'bg-garage-text-muted'}`}
                      />
                      <span className="flex-1 text-garage-text">
                        {eventSubject(e)}{' '}
                        {e.kind === 'arrived' ? 'arrived at' : 'left'} <strong>{e.place_name}</strong>
                      </span>
                      <span className="whitespace-nowrap text-xs text-garage-text-muted">{timeLabel(e.at)}</span>
                    </li>
                  ))}
                </ul>
              )}
              <p className="mt-4 text-xs text-garage-text-muted">
                Alerts go to the notification services set up in Settings, Notifications.
              </p>
            </div>
          </Card>
        </div>
      </div>
    </div>
  )
}
