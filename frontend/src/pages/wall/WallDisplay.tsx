/**
 * A wall-tablet page for Home Assistant / Homebridge dashboards.
 *
 * Open /wall#key=<widget key> (or embed it in a Home Assistant "Webpage" card).
 * No sign-in: the widget key reads only the family's map and SOS alerts, and
 * it never leaves the browser except as a header to this server.
 * Shows everyone on a big map; an SOS takes over the whole screen in red.
 */
import { useCallback, useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import axios from 'axios'
import { MapPin, Navigation, Phone, Volume2, VolumeX } from 'lucide-react'
import HubMap from '../hub/HubMap'
import type { LivePerson } from '../../services/trackingService'
import { withBase } from '../../utils/basePath'
import { ago } from '../hub/hubFormat'

interface HomePerson {
  user_id: number
  name: string
  first_name: string
  marker_color: string | null
  latitude: number
  longitude: number
  updated: string
  speed_kmh: number | null
  battery_pct: number | null
  at_place: string | null
  approximate: boolean
  sos: boolean
}

interface HomeAlert {
  id: number
  user_id: number
  name: string
  kind: string
  message: string
  latitude: number | null
  longitude: number | null
  created_at: string
}

interface HomeFamily {
  people: HomePerson[]
  alerts: HomeAlert[]
  sos_active: boolean
}

const POLL_MS = 10_000

function readKey(): string {
  const hash = new URLSearchParams(window.location.hash.replace(/^#/, ''))
  const fromUrl = hash.get('key') ?? new URLSearchParams(window.location.search).get('key')
  if (fromUrl) {
    try { localStorage.setItem('wall.key', fromUrl) } catch { /* private mode */ }
    return fromUrl
  }
  try { return localStorage.getItem('wall.key') ?? '' } catch { return '' }
}

function asLive(p: HomePerson): LivePerson {
  return {
    driver: {
      user_id: p.user_id, name: p.name, avatar_url: null, marker_style: 'initials', marker_icon: '',
      marker_color: p.marker_color, seen_at: p.updated,
    },
    latitude: p.latitude, longitude: p.longitude, timestamp: p.updated,
    speed_kmh: p.speed_kmh, battery_pct: p.battery_pct, at_place: p.at_place,
    paused: false, approximate: p.approximate, in_vin: null,
  } as unknown as LivePerson
}

/** A soft two-tone alarm made in the browser (no sound file needed). */
function useAlarm(on: boolean): void {
  useEffect(() => {
    if (!on) return
    let ctx: AudioContext | null = null
    try { ctx = new AudioContext() } catch { return }
    let stop = false
    const beep = (t: number, f: number) => {
      if (!ctx) return
      const o = ctx.createOscillator(); const g = ctx.createGain()
      o.frequency.value = f; o.type = 'sine'
      g.gain.setValueAtTime(0.0001, t); g.gain.exponentialRampToValueAtTime(0.4, t + 0.02)
      g.gain.exponentialRampToValueAtTime(0.0001, t + 0.35)
      o.connect(g).connect(ctx.destination); o.start(t); o.stop(t + 0.4)
    }
    const loop = () => {
      if (stop || !ctx) return
      const t = ctx.currentTime
      beep(t, 880); beep(t + 0.45, 660)
      window.setTimeout(loop, 2000)
    }
    loop()
    return () => { stop = true; void ctx?.close() }
  }, [on])
}

function Clock(): ReactElement {
  const [now, setNow] = useState(() => new Date())
  useEffect(() => { const t = window.setInterval(() => setNow(new Date()), 15_000); return () => window.clearInterval(t) }, [])
  return <span>{now.toLocaleTimeString([], { hour: 'numeric', minute: '2-digit' })}</span>
}

export default function WallDisplay(): ReactElement {
  const key = useMemo(readKey, [])
  const [data, setData] = useState<HomeFamily | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [fitKey, setFitKey] = useState(0)
  const [sound, setSound] = useState(false)
  const [hidden, setHidden] = useState<Set<number>>(new Set())
  const first = useRef(true)

  const load = useCallback(async () => {
    if (!key) return
    try {
      const res = await axios.get<HomeFamily>(withBase('/api/home/family'), { headers: { 'X-API-Key': key } })
      setData(res.data)
      setError(null)
      if (first.current) { first.current = false; setFitKey((k) => k + 1) }
    } catch (e) {
      setError(axios.isAxiosError(e) && e.response?.status === 401 ? 'That key isn’t working. Make a new widget key on the website.' : 'Can’t reach the server right now. Trying again…')
    }
  }, [key])

  useEffect(() => {
    void load()
    const t = window.setInterval(() => void load(), POLL_MS)
    return () => window.clearInterval(t)
  }, [load])

  const people = useMemo(() => (data?.people ?? []).map(asLive), [data])
  const sosIds = useMemo(() => new Set((data?.people ?? []).filter((p) => p.sos).map((p) => p.user_id)), [data])
  const showing = (data?.alerts ?? []).filter((a) => !hidden.has(a.id))
  const alert = showing[0]
  useAlarm(sound && !!alert)

  if (!key) {
    return (
      <div className="flex min-h-screen items-center justify-center bg-bg p-8 text-center text-text">
        <div className="max-w-md">
          <h1 className="text-3xl">Wall display</h1>
          <p className="mt-3 text-text-mute">Add your widget key to the address, like <code>/wall#key=gt_…</code>. Make one on the website under Settings › Widget keys.</p>
        </div>
      </div>
    )
  }

  return (
    <div className="relative h-screen w-screen overflow-hidden bg-bg text-text">
      <div className="absolute inset-0">
        <HubMap people={people} selectedId={null} sosIds={sosIds} onSelect={() => setFitKey((k) => k + 1)} fitKey={fitKey} />
      </div>

      {/* Top bar: clock, sound, status */}
      <div className="pointer-events-none absolute inset-x-0 top-0 flex items-center justify-between p-5">
        <div className="pointer-events-auto rounded-panel bg-(--nav-bg) px-5 py-3 text-3xl font-display shadow-lg backdrop-blur"><Clock /></div>
        <div className="pointer-events-auto flex items-center gap-3">
          {error ? <span className="rounded-panel bg-(--nav-bg) px-4 py-2 text-sm text-danger backdrop-blur">{error}</span> : null}
          <button
            type="button"
            onClick={() => setSound((s) => !s)}
            className="flex items-center gap-2 rounded-panel bg-(--nav-bg) px-4 py-3 text-sm font-semibold shadow-lg backdrop-blur"
            aria-pressed={sound}
          >
            {sound ? <Volume2 size={18} /> : <VolumeX size={18} />}
            {sound ? 'Alarm sound on' : 'Tap to allow alarm sound'}
          </button>
        </div>
      </div>

      {/* People along the bottom */}
      <div className="absolute inset-x-0 bottom-0 flex gap-3 overflow-x-auto p-5">
        {(data?.people ?? []).map((p) => (
          <div key={p.user_id} className={`min-w-52 rounded-card bg-(--nav-bg) p-4 shadow-lg backdrop-blur ${p.sos ? 'ring-4 ring-danger' : ''}`}>
            <div className="flex items-center gap-3">
              <span className="flex h-11 w-11 items-center justify-center rounded-full text-lg font-bold text-white" style={{ background: p.marker_color || '#4c84e6' }}>
                {p.first_name.slice(0, 1)}
              </span>
              <div className="min-w-0">
                <div className="truncate text-lg font-semibold">{p.first_name}</div>
                <div className="truncate text-sm text-text-mute">
                  {p.sos ? <span className="font-semibold text-danger">Needs help</span> : p.at_place ?? (p.speed_kmh && p.speed_kmh > 8 ? 'Driving' : 'Out')}
                </div>
              </div>
            </div>
            <div className="mt-2 flex justify-between text-xs text-text-mute">
              <span>{ago(p.updated)}</span>
              {p.battery_pct != null ? <span>🔋 {Math.round(p.battery_pct)}%</span> : null}
            </div>
          </div>
        ))}
      </div>

      {/* SOS takes over the screen */}
      {alert ? (
        <div className="absolute inset-0 z-50 flex flex-col items-center justify-center bg-[#b4161b]/95 p-10 text-center text-white" role="alert">
          <div className="absolute inset-0 animate-pulse bg-[#e5484d]/30" aria-hidden />
          <div className="relative">
            <div className="text-xl font-bold tracking-widest">{alert.kind === 'crash' ? 'POSSIBLE CRASH' : 'SOS'}</div>
            <h1 className="mt-3 text-6xl leading-tight">{alert.name} {alert.kind === 'crash' ? 'may have been in a crash' : 'needs help'}</h1>
            <p className="mt-4 text-2xl opacity-90">{ago(alert.created_at)}{alert.message ? ` · ${alert.message}` : ''}</p>
            {showing.length > 1 ? <p className="mt-2 text-lg opacity-80">and {showing.length - 1} more alert{showing.length > 2 ? 's' : ''}</p> : null}
            <div className="mt-10 flex flex-wrap justify-center gap-4">
              {alert.latitude != null && alert.longitude != null ? (
                <a
                  href={`https://www.google.com/maps/search/?api=1&query=${alert.latitude},${alert.longitude}`}
                  target="_blank" rel="noreferrer"
                  className="flex items-center gap-2 rounded-card bg-white px-7 py-4 text-xl font-bold text-[#b4161b]"
                >
                  <Navigation size={22} /> Directions
                </a>
              ) : null}
              <a href="tel:911" className="flex items-center gap-2 rounded-card bg-white px-7 py-4 text-xl font-bold text-[#b4161b]">
                <Phone size={22} /> Call 911
              </a>
              <button
                type="button"
                onClick={() => setHidden((h) => new Set(h).add(alert.id))}
                className="flex items-center gap-2 rounded-card border-2 border-white px-7 py-4 text-xl font-bold"
              >
                <MapPin size={22} /> Show the map
              </button>
            </div>
            <p className="mt-8 text-base opacity-80">This goes away by itself when {alert.name.split(' ')[0]} says they’re safe.</p>
          </div>
        </div>
      ) : null}
    </div>
  )
}
