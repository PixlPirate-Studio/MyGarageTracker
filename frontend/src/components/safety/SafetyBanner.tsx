/**
 * Safety alerts on the dashboard (GarageTracker): a red banner for an SOS or a
 * possible crash nobody has cleared, and the day's check-ins and warnings.
 */
import { useCallback, useEffect, useState, type ReactElement } from 'react'
import { AlertTriangle, BatteryLow, Gauge, MapPin, ShieldCheck } from 'lucide-react'
import { safetyService, safetyTitle, type SafetyEvent } from '../../services/safetyService'
import { parseUtc } from '../../services/placesService'

function ago(iso: string, now: number): string {
  const minutes = Math.round((now - parseUtc(iso).getTime()) / 60000)
  if (minutes < 1) return 'just now'
  if (minutes < 60) return `${minutes} min ago`
  return `${Math.round(minutes / 60)} hr ago`
}

function mapLink(e: SafetyEvent): string | null {
  if (e.latitude === null || e.longitude === null) return null
  return `https://maps.apple.com/?ll=${e.latitude},${e.longitude}&q=${encodeURIComponent(e.name)}`
}

const URGENT_FOR_MS = 6 * 3600 * 1000

export default function SafetyBanner(): ReactElement | null {
  const [events, setEvents] = useState<SafetyEvent[]>([])
  const [now, setNow] = useState(0)

  const load = useCallback(async (): Promise<void> => {
    try {
      const fresh = await safetyService.events(24)
      setNow(Date.now())
      setEvents(Array.isArray(fresh) ? fresh : [])
    } catch {
      // Sign-in off or an older server: nothing to show.
    }
  }, [])

  useEffect(() => {
    void load()
    const timer = window.setInterval(() => void load(), 30000)
    return () => window.clearInterval(timer)
  }, [load])

  const urgent = events.filter(
    (e) =>
      (e.kind === 'sos' || e.kind === 'crash') &&
      !e.resolved_at &&
      now - parseUtc(e.created_at).getTime() < URGENT_FOR_MS,
  )
  const rest = events.filter((e) => !urgent.includes(e) && e.kind !== 'sos' && e.kind !== 'crash').slice(0, 4)
  if (urgent.length === 0 && rest.length === 0) return null

  return (
    <div className="space-y-2">
      {urgent.map((e) => {
        const link = mapLink(e)
        return (
          <div
            key={e.id}
            role="alert"
            className="flex flex-wrap items-center gap-3 rounded-xl border border-danger bg-danger/15 p-4"
          >
            <AlertTriangle aria-hidden="true" className="h-6 w-6 text-danger" />
            <div className="min-w-0 flex-1">
              <p className="font-semibold text-garage-text">{safetyTitle(e)}</p>
              <p className="text-sm text-garage-text-muted">
                {ago(e.created_at, now)}
                {e.message ? ` · ${e.message}` : ''}
              </p>
            </div>
            {link && (
              <a
                href={link}
                target="_blank"
                rel="noreferrer"
                className="rounded-lg bg-danger px-3 py-2 text-sm font-semibold text-white"
              >
                Show on map
              </a>
            )}
          </div>
        )
      })}
      {rest.length > 0 && (
        <div className="flex flex-wrap gap-2">
          {rest.map((e) => {
            const Icon =
              e.kind === 'low_battery'
                ? BatteryLow
                : e.kind === 'speeding'
                  ? Gauge
                  : e.kind === 'checkin'
                    ? MapPin
                    : ShieldCheck
            return (
              <span
                key={e.id}
                className="inline-flex items-center gap-1.5 rounded-full border border-garage-border bg-garage-surface px-3 py-1 text-xs text-garage-text"
              >
                <Icon aria-hidden="true" className="h-3.5 w-3.5 text-garage-text-muted" />
                {safetyTitle(e)} · {ago(e.created_at, now)}
              </span>
            )
          })}
        </div>
      )}
    </div>
  )
}
