/**
 * A guest link's page (GarageTracker): one person's live location, for
 * someone without an account. Opened from /share/<secret>; no sign-in. It
 * refreshes every 20 seconds and stops working when the link expires.
 */
import { useCallback, useEffect, useRef, useState, type ReactElement } from 'react'
import { useParams } from 'react-router-dom'
import { Clock, MapPinOff, PauseCircle } from 'lucide-react'
import type { Marker } from 'maplibre-gl'
import { useMapLibre } from '../hooks/useMapLibre'
import { withBase } from '../utils/basePath'

interface Shared {
  name: string
  latitude: number | null
  longitude: number | null
  timestamp: string | null
  battery_pct: number | null
  paused: boolean
  approximate: boolean
  expires_at: string
}

const REFRESH_MS = 20_000

function utc(value: string): Date {
  return new Date(/[zZ]|[+-]\d\d:\d\d$/.test(value) ? value : `${value}Z`)
}

function ago(when: Date, now: Date): string {
  const minutes = Math.round((now.getTime() - when.getTime()) / 60_000)
  if (minutes < 1) return 'just now'
  if (minutes < 60) return `${minutes} min ago`
  const hours = Math.round(minutes / 60)
  return hours === 1 ? '1 hour ago' : `${hours} hours ago`
}

function initials(name: string): string {
  return (
    name
      .split(' ')
      .slice(0, 2)
      .map((part) => part[0] ?? '')
      .join('')
      .toUpperCase() || '?'
  )
}

export default function SharedLocation(): ReactElement {
  const { token = '' } = useParams()
  const containerRef = useRef<HTMLDivElement | null>(null)
  const { map, lib, styleVersion } = useMapLibre(containerRef, { zoom: 13 })
  const markerRef = useRef<Marker | null>(null)
  const centered = useRef(false)
  const [data, setData] = useState<Shared | null>(null)
  const [gone, setGone] = useState(false)
  const [now, setNow] = useState(() => new Date())

  const load = useCallback(async () => {
    try {
      const response = await fetch(withBase(`/api/share/${encodeURIComponent(token)}`))
      if (response.status === 404) {
        setGone(true)
        return
      }
      if (response.ok) setData((await response.json()) as Shared)
    } catch {
      // Offline for a moment: keep what's shown and try again later.
    }
    setNow(new Date())
  }, [token])

  useEffect(() => {
    void load()
    const timer = window.setInterval(() => void load(), REFRESH_MS)
    return () => window.clearInterval(timer)
  }, [load])

  useEffect(() => {
    if (!map || !lib || !data || data.latitude == null || data.longitude == null) return
    const spot: [number, number] = [data.longitude, data.latitude]
    if (!markerRef.current) {
      const el = document.createElement('div')
      el.style.cssText =
        'width:44px;height:44px;border-radius:9999px;background:#6366f1;color:#fff;display:flex;' +
        'align-items:center;justify-content:center;font:600 15px system-ui;border:3px solid #fff;' +
        'box-shadow:0 2px 6px rgba(0,0,0,.35)'
      el.textContent = initials(data.name)
      markerRef.current = new lib.Marker({ element: el }).setLngLat(spot).addTo(map)
    } else {
      markerRef.current.setLngLat(spot)
    }
    if (!centered.current) {
      map.jumpTo({ center: spot, zoom: data.approximate ? 12 : 15 })
      centered.current = true
    }
  }, [map, lib, data, styleVersion])

  if (gone) {
    return (
      <div className="min-h-screen flex items-center justify-center bg-garage-bg p-6">
        <div className="max-w-sm text-center space-y-3">
          <MapPinOff className="w-10 h-10 mx-auto text-garage-text-muted" />
          <h1 className="text-xl font-semibold text-garage-text">This link has ended</h1>
          <p className="text-garage-text-muted">
            The person who sent it stopped sharing, or it expired.
          </p>
        </div>
      </div>
    )
  }

  const seen = data?.timestamp ? utc(data.timestamp) : null
  const expires = data ? utc(data.expires_at) : null
  return (
    <div className="h-screen flex flex-col bg-garage-bg">
      <div className="p-4 border-b border-garage-border bg-garage-surface">
        <h1 className="text-lg font-semibold text-garage-text">
          {data ? `${data.name}'s location` : 'Loading...'}
        </h1>
        {data && (
          <p className="text-sm text-garage-text-muted flex flex-wrap items-center gap-x-3 gap-y-1">
            {data.paused ? (
              <span className="flex items-center gap-1">
                <PauseCircle className="w-4 h-4" /> Sharing is paused right now
              </span>
            ) : seen ? (
              <span>Updated {ago(seen, now)}</span>
            ) : (
              <span>No location yet</span>
            )}
            {data.approximate && !data.paused && <span>Rough area only</span>}
            {data.battery_pct != null && <span>Battery {Math.round(data.battery_pct)}%</span>}
            {expires && (
              <span className="flex items-center gap-1">
                <Clock className="w-4 h-4" /> Link ends{' '}
                {expires.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}
              </span>
            )}
          </p>
        )}
      </div>
      <div ref={containerRef} className="flex-1" />
      <p className="text-xs text-center text-garage-text-muted p-2">
        Shared with GarageTracker. Nothing about you is collected.
      </p>
    </div>
  )
}
