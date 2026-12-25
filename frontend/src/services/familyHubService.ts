/**
 * The website's family hub (map, people, driving, safety), matching the
 * iPhone app. The app never needs the server; this is the server's own view.
 */
import api from './api'
import type { HistoryPoint, HistoryResponse, HistoryStop } from './placesService'
import { parseUtc } from './placesService'

export interface FamilyDriver {
  user_id: number
  name: string
  avatar_url: string | null
  drives: number
  distance_km: number
  max_speed_kmh: number
  hard_brakes: number
  rapid_accels: number
  speeding_seconds: number
  phone_seconds: number
  score: number | null
}

export interface FamilyWeek {
  week_start: string
  drives: number
  distance_km: number
  people: FamilyDriver[]
}

export interface DriveSummary {
  id: number
  started_at: string
  ended_at: string
  distance_km: number
  max_speed_kmh: number
  hard_brakes: number
  rapid_accels: number
  speeding_seconds: number
  phone_seconds: number
  score: number
}

export interface AlertSettings {
  speed_alert_kmh: number
  notify_safety_alerts: boolean
  notify_low_battery: boolean
  notify_place_alerts: boolean
  notify_arrival_alerts: boolean
  notify_weather_alerts: boolean
  notify_drive_completed: boolean
  notify_flights: boolean
  notify_pet_routines: boolean
  notify_inactivity: boolean
  nudges_enabled: boolean
}

export const NUDGES = [
  { kind: 'slow_down', label: 'Slow down', emoji: '🚸' },
  { kind: 'love', label: 'Love you', emoji: '❤️' },
  { kind: 'pick_me_up', label: 'Pick me up', emoji: '✋' },
  { kind: 'be_safe', label: 'Be safe', emoji: '🙏' },
] as const

export const familyHubService = {
  async week(weeksAgo: number): Promise<FamilyWeek> {
    return (await api.get<FamilyWeek>('/driving/family', { params: { weeks_ago: weeksAgo } })).data
  },
  async recentDrives(userId: number): Promise<DriveSummary[]> {
    const report = (await api.get<{ recent?: DriveSummary[] }>('/driving/report', { params: { user_id: userId, days: 30 } })).data
    return report.recent ?? []
  },
  async nudge(userId: number, kind: string): Promise<void> {
    await api.post('/nudges', { to_user_id: userId, kind })
  },
  async ring(userId: number): Promise<void> {
    await api.post('/safety/ring', { user_id: userId })
  },
  async sos(latitude: number | null, longitude: number | null, message: string): Promise<void> {
    await api.post('/safety/sos', { latitude, longitude, kind: 'sos', message })
  },
  async alertSettings(): Promise<AlertSettings> {
    return (await api.get<AlertSettings>('/safety/settings')).data
  },
  async saveAlertSettings(next: AlertSettings): Promise<AlertSettings> {
    return (await api.put<AlertSettings>('/safety/settings', next)).data
  },
}

/** One drive in a day: from one stop to the next (a new drive after each stop of 5+ minutes). */
export interface DayDrive {
  start: Date
  end: Date
  points: HistoryPoint[]
  from: HistoryStop | null
  to: HistoryStop | null
  distanceKm: number
  topSpeedKmh: number | null
  summary: DriveSummary | null
}

function meters(a: HistoryPoint, b: HistoryPoint): number {
  const r = 6371000
  const toRad = (d: number) => (d * Math.PI) / 180
  const dLat = toRad(b.latitude - a.latitude)
  const dLon = toRad(b.longitude - a.longitude)
  const h = Math.sin(dLat / 2) ** 2 + Math.cos(toRad(a.latitude)) * Math.cos(toRad(b.latitude)) * Math.sin(dLon / 2) ** 2
  return 2 * r * Math.asin(Math.sqrt(h))
}

export function splitDrives(day: HistoryResponse, summaries: DriveSummary[] = []): DayDrive[] {
  const points = [...day.points].sort((a, b) => parseUtc(a.timestamp).getTime() - parseUtc(b.timestamp).getTime())
  if (points.length < 2) return []
  const stops = [...day.stops].sort((a, b) => parseUtc(a.started_at).getTime() - parseUtc(b.started_at).getTime())
  const windows: { start: number; end: number; from: HistoryStop | null; to: HistoryStop | null }[] = []
  let cursor = parseUtc(points[0].timestamp).getTime()
  let previous: HistoryStop | null = null
  for (const stop of stops) {
    const s = parseUtc(stop.started_at).getTime()
    if (s > cursor) windows.push({ start: cursor, end: s, from: previous, to: stop })
    cursor = Math.max(cursor, parseUtc(stop.ended_at).getTime())
    previous = stop
  }
  const last = parseUtc(points[points.length - 1].timestamp).getTime()
  if (last > cursor) windows.push({ start: cursor, end: last, from: previous, to: null })

  const drives: DayDrive[] = []
  for (const w of windows) {
    const inside = points.filter((p) => {
      const t = parseUtc(p.timestamp).getTime()
      return t >= w.start && t <= w.end
    })
    if (inside.length < 2) continue
    let m = 0
    for (let i = 1; i < inside.length; i++) m += meters(inside[i - 1], inside[i])
    if (m < 400) continue
    const start = parseUtc(inside[0].timestamp)
    const end = parseUtc(inside[inside.length - 1].timestamp)
    const summary =
      summaries.find((s) => parseUtc(s.started_at).getTime() < end.getTime() + 120_000 && parseUtc(s.ended_at).getTime() > start.getTime() - 120_000) ?? null
    const speeds = inside.map((p) => p.speed_kmh).filter((v): v is number => v != null)
    drives.push({
      start, end, points: inside, from: w.from, to: w.to, distanceKm: m / 1000,
      topSpeedKmh: speeds.length ? Math.max(...speeds) : summary?.max_speed_kmh ?? null,
      summary,
    })
  }
  return drives.sort((a, b) => b.start.getTime() - a.start.getTime())
}

export function riskyCount(s: DriveSummary | null): number {
  if (!s) return 0
  return s.hard_brakes + s.rapid_accels + (s.speeding_seconds > 30 ? 1 : 0) + (s.phone_seconds > 30 ? 1 : 0)
}

/** A name for a spot: a saved place, else the business or street there.
 *  Your own server looks it up, so the browser never sends locations elsewhere. */
const nameCache = new Map<string, Promise<{ name: string; address: string | null }>>()
export function spotName(lat: number, lon: number): Promise<{ name: string; address: string | null }> {
  const key = `${lat.toFixed(4)},${lon.toFixed(4)}`
  let hit = nameCache.get(key)
  if (!hit) {
    hit = api
      .get<{ name: string; address: string | null }>('/places/name', { params: { lat, lon } })
      .then((r) => r.data)
      .catch(() => ({ name: 'A stop', address: null }))
    nameCache.set(key, hit)
  }
  return hit
}

export function ymd(d: Date): string {
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, '0')}-${String(d.getDate()).padStart(2, '0')}`
}

export default familyHubService
