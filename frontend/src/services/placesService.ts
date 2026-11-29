/**
 * Places and trip timeline API client (GarageTracker).
 */
import api from './api'

export interface Place {
  id: number
  name: string
  latitude: number
  longitude: number
  radius_m: number
  notify: boolean
  vehicles_inside: string[]
}

export interface PlaceInput {
  name: string
  latitude: number
  longitude: number
  radius_m: number
  notify: boolean
}

export interface PlaceEvent {
  id: number
  vin: string | null
  vehicle_name: string | null
  user_id: number | null
  place_id: number
  place_name: string
  kind: 'arrived' | 'left' | string
  driver_name: string | null
  at: string
}

export interface HistoryPoint {
  latitude: number
  longitude: number
  timestamp: string
  speed_kmh: number | null
}

export interface HistoryStop {
  latitude: number
  longitude: number
  started_at: string
  ended_at: string
  place_name: string | null
}

export interface HistoryResponse {
  vin: string | null
  user_id: number | null
  date: string
  points: HistoryPoint[]
  stops: HistoryStop[]
  events: PlaceEvent[]
  distance_km: number
  moving_seconds: number
  top_speed_kmh: number | null
}

export const placesService = {
  async list(): Promise<Place[]> {
    return (await api.get<Place[]>('/places')).data
  },
  async create(input: PlaceInput): Promise<Place> {
    return (await api.post<Place>('/places', input)).data
  },
  async update(id: number, input: PlaceInput): Promise<Place> {
    return (await api.put<Place>(`/places/${id}`, input)).data
  },
  async remove(id: number): Promise<void> {
    await api.delete(`/places/${id}`)
  },
  async events(limit = 50): Promise<PlaceEvent[]> {
    return (await api.get<PlaceEvent[]>('/places/events', { params: { limit } })).data
  },
  /** One vehicle's day ({ vin }) or one person's ({ userId }). */
  async history(target: { vin: string } | { userId: number }, date: string): Promise<HistoryResponse> {
    const who = 'vin' in target ? { vin: target.vin } : { user_id: target.userId }
    return (
      await api.get<HistoryResponse>('/tracking/history', {
        params: { ...who, date, tz_offset_minutes: new Date(`${date}T12:00:00`).getTimezoneOffset() },
      })
    ).data
  },
}

/** The API sends naive UTC timestamps. */
export function parseUtc(ts: string): Date {
  return new Date(/[zZ]|[+-]\d\d:?\d\d$/.test(ts) ? ts : `${ts}Z`)
}

/** "Rachel (My Truck) arrived at" / "My Truck left" / "Rachel arrived at". */
export function eventSubject(e: PlaceEvent): string {
  if (e.driver_name && e.vehicle_name) return `${e.driver_name} (${e.vehicle_name})`
  return e.driver_name ?? e.vehicle_name ?? 'Someone'
}

export default placesService
