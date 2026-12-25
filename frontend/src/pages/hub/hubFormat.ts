/** Small formatting helpers for the family hub pages. */
import { parseUtc } from '../../services/placesService'

export function distance(km: number, metric: boolean): string {
  return metric ? `${km.toFixed(km < 10 ? 1 : 0)} km` : `${(km / 1.609344).toFixed(km < 16 ? 1 : 0)} mi`
}

export function speed(kmh: number, metric: boolean): string {
  return metric ? `${Math.round(kmh)} km/h` : `${Math.round(kmh / 1.609344)} mph`
}

export function ago(ts: string | Date, now = Date.now()): string {
  const t = typeof ts === 'string' ? parseUtc(ts).getTime() : ts.getTime()
  const minutes = Math.max(0, Math.round((now - t) / 60000))
  if (minutes < 1) return 'just now'
  if (minutes < 60) return `${minutes} min ago`
  const hours = Math.round(minutes / 60)
  if (hours < 48) return `${hours} hr ago`
  return `${Math.round(hours / 24)} days ago`
}

/** "3 hr, 31 min" */
export function length(from: Date, to: Date): string {
  const minutes = Math.max(1, Math.round((to.getTime() - from.getTime()) / 60000))
  if (minutes < 60) return `${minutes} min`
  return `${Math.floor(minutes / 60)} hr, ${minutes % 60} min`
}

export function clock(d: Date): string {
  return d.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })
}

export const LIVE_MS = 5 * 60_000
