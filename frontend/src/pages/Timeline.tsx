/**
 * Timeline (GarageTracker): where a vehicle, or a person, went on a day. The route on a
 * map, where it stopped and for how long, and when it came and went from
 * your places.
 */
import { useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { useSearchParams } from 'react-router-dom'
import { ChevronLeft, ChevronRight, Loader2 } from 'lucide-react'
import type { GeoJSONSource, Marker } from 'maplibre-gl'
import { PageHeader, Card } from '../components/ui'
import { vehicleService } from '../services/vehicleService'
import { profileService, type Person } from '../services/profileService'
import { placesService, parseUtc, type HistoryResponse } from '../services/placesService'
import { useMapLibre } from '../hooks/useMapLibre'
import MapLookPicker from '../components/maps/MapLookPicker'
import { useAccountUnitPreference } from '../hooks/useUnitPreference'
import { UnitConverter } from '../utils/units'

const SOURCE = 'gt-route'
const ROUTE_COLOR = '#3b82f6'

interface VehicleOption {
  vin: string
  label: string
}

function localDate(d: Date): string {
  const pad = (n: number): string => String(n).padStart(2, '0')
  return `${d.getFullYear()}-${pad(d.getMonth() + 1)}-${pad(d.getDate())}`
}

function shiftDate(date: string, days: number): string {
  const d = new Date(`${date}T12:00:00`)
  d.setDate(d.getDate() + days)
  return localDate(d)
}

function clock(ts: string): string {
  return parseUtc(ts).toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
}

function duration(seconds: number): string {
  const m = Math.round(seconds / 60)
  if (m < 60) return `${m} min`
  return `${Math.floor(m / 60)} h ${m % 60} min`
}

type Item =
  | { kind: 'stop'; at: string; until: string; label: string }
  | { kind: 'event'; at: string; label: string }

export default function Timeline(): ReactElement {
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const [params, setParams] = useSearchParams()
  const [vehicles, setVehicles] = useState<VehicleOption[]>([])
  const [people, setPeople] = useState<Person[]>([])
  const userParam = params.get('user')
  const userId = userParam && /^\d+$/.test(userParam) ? Number(userParam) : null
  const vin = userId !== null ? '' : (params.get('vin') ?? vehicles[0]?.vin ?? '')
  const selection = userId !== null ? `user:${userId}` : vin ? `vin:${vin}` : ''
  const date = params.get('date') ?? localDate(new Date())
  const today = localDate(new Date())
  const [day, setDay] = useState<HistoryResponse | null>(null)
  const [loading, setLoading] = useState(false)
  const [failed, setFailed] = useState(false)
  const containerRef = useRef<HTMLDivElement | null>(null)
  const { map, lib, styleVersion, error } = useMapLibre(containerRef, { zoom: 11 })
  const stopMarkers = useRef<Marker[]>([])

  useEffect(() => {
    vehicleService
      .list()
      .then((data) =>
        setVehicles(
          data.vehicles.map((v) => ({
            vin: v.vin,
            label: v.nickname || [v.year, v.make, v.model].filter(Boolean).join(' ') || v.vin,
          })),
        ),
      )
      .catch(() => setFailed(true))
    profileService
      .listPeople()
      .then(setPeople)
      .catch(() => undefined)
  }, [])

  useEffect(() => {
    if (!vin && userId === null) return
    let cancelled = false
    setLoading(true)
    setFailed(false)
    placesService
      .history(userId !== null ? { userId } : { vin }, date)
      .then((d) => {
        if (!cancelled) setDay(d)
      })
      .catch(() => {
        if (!cancelled) {
          setDay(null)
          setFailed(true)
        }
      })
      .finally(() => {
        if (!cancelled) setLoading(false)
      })
    return () => {
      cancelled = true
    }
  }, [vin, userId, date])

  const set = (key: string, value: string): void => {
    const next = new URLSearchParams(params)
    next.set(key, value)
    if (!next.get('date')) next.set('date', date)
    setParams(next, { replace: true })
  }

  const choose = (value: string): void => {
    const next = new URLSearchParams(params)
    next.delete('vin')
    next.delete('user')
    const [kind, id] = value.split(':', 2)
    next.set(kind === 'user' ? 'user' : 'vin', id)
    next.set('date', date)
    setParams(next, { replace: true })
  }

  // Route line.
  const line = useMemo<GeoJSON.FeatureCollection>(
    () => ({
      type: 'FeatureCollection',
      features:
        day && day.points.length > 1
          ? [
              {
                type: 'Feature',
                properties: {},
                geometry: { type: 'LineString', coordinates: day.points.map((p) => [p.longitude, p.latitude]) },
              },
            ]
          : [],
    }),
    [day],
  )

  useEffect(() => {
    if (!map || styleVersion === 0) return
    const existing = map.getSource(SOURCE) as GeoJSONSource | undefined
    if (existing) existing.setData(line)
    else {
      map.addSource(SOURCE, { type: 'geojson', data: line })
      map.addLayer({
        id: `${SOURCE}-line`,
        type: 'line',
        source: SOURCE,
        layout: { 'line-join': 'round', 'line-cap': 'round' },
        paint: { 'line-color': ROUTE_COLOR, 'line-width': 5, 'line-opacity': 0.9 },
      })
    }
  }, [map, styleVersion, line])

  // Stop pins, and frame the day.
  useEffect(() => {
    if (!map || !lib) return
    stopMarkers.current.forEach((m) => m.remove())
    stopMarkers.current = []
    if (!day) return
    day.stops.forEach((s) => {
      const pin = new lib.Marker({ color: '#f59e0b' })
        .setLngLat([s.longitude, s.latitude])
        .setPopup(
          new lib.Popup({ offset: 24 }).setText(
            `${s.place_name ?? 'Stopped'} · ${clock(s.started_at)} to ${clock(s.ended_at)}`,
          ),
        )
        .addTo(map)
      stopMarkers.current.push(pin)
    })
    if (day.points.length > 0) {
      const bounds = new lib.LngLatBounds()
      day.points.forEach((p) => bounds.extend([p.longitude, p.latitude]))
      map.fitBounds(bounds, { padding: 50, maxZoom: 15, duration: 0 })
    }
  }, [map, lib, day])

  const items = useMemo<Item[]>(() => {
    if (!day) return []
    const list: Item[] = [
      ...day.stops.map((s) => ({
        kind: 'stop' as const,
        at: s.started_at,
        until: s.ended_at,
        label: s.place_name ? `At ${s.place_name}` : 'Stopped',
      })),
      ...day.events.map((e) => ({
        kind: 'event' as const,
        at: e.at,
        label: `${e.kind === 'arrived' ? 'Arrived at' : 'Left'} ${e.place_name}${
          userId === null && e.driver_name ? ` (${e.driver_name})` : e.vehicle_name && userId !== null ? ` in ${e.vehicle_name}` : ''
        }`,
      })),
    ]
    return list.sort((a, b) => parseUtc(a.at).getTime() - parseUtc(b.at).getTime())
  }, [day, userId])

  const distance = day
    ? metric
      ? `${day.distance_km.toFixed(1)} km`
      : `${(day.distance_km / UnitConverter.MILES_TO_KM).toFixed(1)} mi`
    : '—'
  const top = day?.top_speed_kmh
    ? metric
      ? `${Math.round(day.top_speed_kmh)} km/h`
      : `${Math.round(day.top_speed_kmh / UnitConverter.MILES_TO_KM)} mph`
    : '—'

  return (
    <div className="container mx-auto px-4 py-8">
      <PageHeader title="Timeline" />
      <div className="mb-4 flex flex-wrap items-center gap-3">
        <label htmlFor="timeline-vehicle" className="sr-only">
          Vehicle or person
        </label>
        <select
          id="timeline-vehicle"
          value={selection}
          onChange={(e) => choose(e.target.value)}
          className="min-h-11 rounded-lg border border-garage-border bg-garage-bg px-3 text-garage-text"
        >
          {people.length > 0 ? (
            <>
              <optgroup label="Vehicles">
                {vehicles.map((v) => (
                  <option key={v.vin} value={`vin:${v.vin}`}>
                    {v.label}
                  </option>
                ))}
              </optgroup>
              <optgroup label="People">
                {people.map((p) => (
                  <option key={p.user_id} value={`user:${p.user_id}`}>
                    {p.name}
                  </option>
                ))}
              </optgroup>
            </>
          ) : (
            vehicles.map((v) => (
              <option key={v.vin} value={`vin:${v.vin}`}>
                {v.label}
              </option>
            ))
          )}
        </select>
        <div className="flex items-center gap-1">
          <button
            type="button"
            aria-label="Previous day"
            onClick={() => set('date', shiftDate(date, -1))}
            className="flex h-11 w-11 items-center justify-center rounded-lg border border-garage-border text-garage-text"
          >
            <ChevronLeft className="h-4 w-4" />
          </button>
          <label htmlFor="timeline-date" className="sr-only">
            Day
          </label>
          <input
            id="timeline-date"
            type="date"
            value={date}
            max={today}
            onChange={(e) => e.target.value && set('date', e.target.value)}
            className="min-h-11 rounded-lg border border-garage-border bg-garage-bg px-3 text-garage-text"
          />
          <button
            type="button"
            aria-label="Next day"
            disabled={date >= today}
            onClick={() => set('date', shiftDate(date, 1))}
            className="flex h-11 w-11 items-center justify-center rounded-lg border border-garage-border text-garage-text disabled:opacity-40"
          >
            <ChevronRight className="h-4 w-4" />
          </button>
        </div>
        {loading && <Loader2 className="h-5 w-5 animate-spin text-(--accent-fg)" />}
      </div>

      <div className="grid gap-6 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
        <div className="space-y-2">
        <div className="relative overflow-hidden rounded-xl border border-garage-border">
          <div ref={containerRef} style={{ height: '460px', width: '100%' }} />
          {error && (
            <p className="absolute inset-0 flex items-center justify-center p-6 text-center text-sm text-garage-text-muted">
              {error}
            </p>
          )}
          {day && day.points.length === 0 && !loading && (
            <p className="pointer-events-none absolute inset-x-0 top-1/2 mx-auto w-fit rounded-full bg-garage-bg/90 px-4 py-2 text-sm text-garage-text">
              {userId !== null ? 'No locations on this day' : 'No trips on this day'}
            </p>
          )}
        </div>
        <MapLookPicker />
        </div>

        <div className="space-y-6">
          <div className="grid grid-cols-3 gap-3">
            <Card>
              <div className="p-4 text-center">
                <div className="text-xs uppercase tracking-wide text-garage-text-muted">Distance</div>
                <div className="font-mono text-lg text-garage-text">{distance}</div>
              </div>
            </Card>
            <Card>
              <div className="p-4 text-center">
                <div className="text-xs uppercase tracking-wide text-garage-text-muted">{userId !== null ? 'Moving' : 'Driving'}</div>
                <div className="font-mono text-lg text-garage-text">{day ? duration(day.moving_seconds) : '—'}</div>
              </div>
            </Card>
            <Card>
              <div className="p-4 text-center">
                <div className="text-xs uppercase tracking-wide text-garage-text-muted">Top speed</div>
                <div className="font-mono text-lg text-garage-text">{top}</div>
              </div>
            </Card>
          </div>

          <Card>
            <div className="p-5">
              <h2 className="mb-3 text-base font-semibold text-garage-text">The day</h2>
              {failed ? (
                <p className="text-sm text-garage-text-muted">Could not load this day.</p>
              ) : items.length === 0 ? (
                <p className="text-sm text-garage-text-muted">No stops or place visits recorded.</p>
              ) : (
                <ol className="relative space-y-4 border-l border-garage-border pl-5">
                  {items.map((item, i) => (
                    <li key={`${item.kind}-${item.at}-${i}`} className="relative">
                      <span
                        aria-hidden="true"
                        className={`absolute -left-[26px] top-1 h-3 w-3 rounded-full border-2 border-garage-surface ${
                          item.kind === 'stop' ? 'bg-yellow-500' : 'bg-primary'
                        }`}
                      />
                      <div className="text-sm font-medium text-garage-text">{item.label}</div>
                      <div className="text-xs text-garage-text-muted">
                        {item.kind === 'stop'
                          ? `${clock(item.at)} to ${clock(item.until)} · ${duration(
                              (parseUtc(item.until).getTime() - parseUtc(item.at).getTime()) / 1000,
                            )}`
                          : clock(item.at)}
                      </div>
                    </li>
                  ))}
                </ol>
              )}
            </div>
          </Card>
        </div>
      </div>
    </div>
  )
}
