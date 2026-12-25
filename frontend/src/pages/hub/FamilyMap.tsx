/**
 * The website's family map, laid out for a computer: the map fills the
 * screen and a panel on the left lists everyone. Click someone for their
 * card: where they are and for how long, battery, today's stops and drives
 * (click a drive to play it back on the map), directions, ring and nudges.
 */
import { useEffect, useMemo, useRef, useState, type ReactElement } from 'react'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { ArrowLeft, BatteryMedium, Bell, ChevronRight, Clock, Gauge, MapPin, Maximize2, Navigation, Pause, Play, TriangleAlert } from 'lucide-react'
import HubMap, { type LngLat } from './HubMap'
import { liveTrackingQuery } from '../../hooks/queries/useLiveTracking'
import type { LivePerson } from '../../services/trackingService'
import { placesService, parseUtc, type HistoryStop } from '../../services/placesService'
import safetyService, { type SafetyEvent } from '../../services/safetyService'
import familyHubService, { NUDGES, riskyCount, spotName, splitDrives, ymd, type DayDrive } from '../../services/familyHubService'
import { useAccountUnitPreference } from '../../hooks/useUnitPreference'
import { withBase } from '../../utils/basePath'
import { initials } from '../../components/maps/markerAppearance'
import { ago, clock, distance, length, LIVE_MS, speed } from './hubFormat'

export function Avatar({ name, url, size = 44, ring }: { name: string; url: string | null; size?: number; ring?: string }): ReactElement {
  return (
    <span
      className="flex flex-none items-center justify-center overflow-hidden rounded-full bg-(--accent-solid) font-semibold text-(--accent-on-solid)"
      style={{ width: size, height: size, fontSize: size * 0.36, boxShadow: ring ? `0 0 0 3px ${ring}` : undefined }}
    >
      {url ? <img src={withBase(url)} alt="" className="h-full w-full object-cover" /> : initials(name)}
    </span>
  )
}

function Battery({ pct }: { pct: number | null }): ReactElement | null {
  if (pct == null) return null
  const low = pct <= 15
  return (
    <span className={`inline-flex items-center gap-1 rounded-pill bg-surface-2 px-2.5 py-1 text-sm font-semibold ${low ? 'text-danger' : 'text-text-dim'}`}>
      <BatteryMedium size={16} aria-hidden /> {Math.round(pct)}%
    </span>
  )
}

/** "Kroger → Home" */
function useStopName(stop: HistoryStop | null, fallback: { latitude: number; longitude: number } | null): string {
  const [name, setName] = useState<string>(stop?.place_name ?? '…')
  useEffect(() => {
    if (stop?.place_name) { setName(stop.place_name); return }
    const spot = stop ?? fallback
    if (!spot) return
    let live = true
    void spotName(spot.latitude, spot.longitude).then((r) => live && setName(r.name))
    return () => { live = false }
  }, [stop, fallback])
  return name
}

/** A drive's shape, drawn small (no map tiles needed). */
function RouteSketch({ drive }: { drive: DayDrive }): ReactElement {
  const pts = drive.points
  const lats = pts.map((p) => p.latitude)
  const lons = pts.map((p) => p.longitude)
  const [minLat, maxLat, minLon, maxLon] = [Math.min(...lats), Math.max(...lats), Math.min(...lons), Math.max(...lons)]
  const w = 320, h = 120, pad = 14
  const span = Math.max(maxLat - minLat, (maxLon - minLon) * 0.78, 1e-6)
  const x = (lon: number) => pad + ((lon - minLon) * 0.78 / span) * (w - pad * 2) + ((w - pad * 2) - ((maxLon - minLon) * 0.78 / span) * (w - pad * 2)) / 2
  const y = (lat: number) => h - pad - ((lat - minLat) / span) * (h - pad * 2) - ((h - pad * 2) - ((maxLat - minLat) / span) * (h - pad * 2)) / 2
  const d = pts.map((p, i) => `${i ? 'L' : 'M'}${x(p.longitude).toFixed(1)},${y(p.latitude).toFixed(1)}`).join(' ')
  const a = pts[0], b = pts[pts.length - 1]
  return (
    <svg viewBox={`0 0 ${w} ${h}`} className="h-28 w-full rounded-tile bg-surface-2" aria-hidden>
      <path d={d} fill="none" stroke="var(--accent)" strokeWidth={4} strokeLinecap="round" strokeLinejoin="round" />
      <circle cx={x(a.longitude)} cy={y(a.latitude)} r={6} fill="var(--accent)" stroke="#fff" strokeWidth={2.5} />
      <circle cx={x(b.longitude)} cy={y(b.latitude)} r={8} fill="#2f5fc4" stroke="#fff" strokeWidth={2.5} />
    </svg>
  )
}

export function DriveCard({ drive, metric, onPlay, active }: { drive: DayDrive; metric: boolean; onPlay: () => void; active: boolean }): ReactElement {
  const from = useStopName(drive.from, drive.points[0])
  const to = useStopName(drive.to, drive.points[drive.points.length - 1])
  const risky = riskyCount(drive.summary)
  const minutes = Math.max(1, Math.round((drive.end.getTime() - drive.start.getTime()) / 60000))
  return (
    <button
      type="button"
      onClick={onPlay}
      className={`w-full overflow-hidden rounded-card border bg-surface text-left transition hover:shadow-card-hover ${active ? 'border-primary' : 'border-border'}`}
    >
      <div className="relative p-3 pb-0">
        <RouteSketch drive={drive} />
        <span className="absolute right-5 bottom-2 inline-flex items-center gap-1 rounded-pill bg-surface/90 px-2.5 py-1 text-xs font-semibold">
          <Play size={12} aria-hidden /> Play
        </span>
      </div>
      <div className="space-y-2 p-4">
        <p className="font-display text-xl font-bold leading-snug">{from} → {to}</p>
        <p className="text-sm text-text-mute">
          {clock(drive.start)} – {clock(drive.end)} · {distance(drive.distanceKm, metric)} · {minutes} min
        </p>
        <div className="flex items-center gap-2">
          {drive.topSpeedKmh != null ? (
            <span className="inline-flex items-center gap-1.5 rounded-pill bg-surface-2 px-3 py-1.5 text-sm font-semibold">
              <Gauge size={15} aria-hidden /> {speed(drive.topSpeedKmh, metric)}
            </span>
          ) : null}
          <span className="flex-1" />
          {risky > 0 ? (
            <span className="rounded-pill bg-danger/10 px-3 py-1.5 text-sm font-semibold text-danger">
              {risky} risky {risky === 1 ? 'moment' : 'moments'}
            </span>
          ) : drive.summary ? (
            <span className="text-sm font-semibold text-(--accent-fg)">Smooth drive</span>
          ) : null}
        </div>
      </div>
    </button>
  )
}

function StopCard({ stop, now }: { stop: HistoryStop; now: boolean }): ReactElement {
  const name = useStopName(stop, null)
  const start = parseUtc(stop.started_at)
  const end = now ? new Date() : parseUtc(stop.ended_at)
  return (
    <div className="flex items-center gap-4 rounded-card border border-border bg-surface p-4">
      <div className="min-w-0 flex-1">
        <p className="font-display text-lg font-bold">At {name}</p>
        <p className="text-sm text-text-mute">{now ? `Since ${clock(start)}` : `${clock(start)} – ${clock(end)}`}</p>
        <span className="mt-2 inline-flex items-center gap-1.5 rounded-pill bg-surface-2 px-3 py-1 text-sm font-semibold">
          <Clock size={14} aria-hidden /> {length(start, end)}
        </span>
      </div>
      <span className="flex h-14 w-14 flex-none items-center justify-center rounded-tile bg-primary/12 text-(--accent-fg)">
        <MapPin size={26} aria-hidden />
      </span>
    </div>
  )
}

/** Plays a drive back: time and speed at each moment, the marker moving on the map. */
function Playback({ drive, metric, onMove, onClose }: { drive: DayDrive; metric: boolean; onMove: (at: LngLat) => void; onClose: () => void }): ReactElement {
  const [progress, setProgress] = useState(0)
  const [playing, setPlaying] = useState(true)
  const [rate, setRate] = useState(30)
  const duration = Math.max(1, drive.end.getTime() - drive.start.getTime())
  const times = useMemo(() => drive.points.map((p) => parseUtc(p.timestamp).getTime()), [drive])
  const at = useMemo(() => {
    const t = drive.start.getTime() + duration * progress
    let i = times.findIndex((v) => v >= t)
    if (i <= 0) i = progress <= 0 ? 0 : times.length - 1
    const a = drive.points[Math.max(0, i - 1)], b = drive.points[i]
    const ta = times[Math.max(0, i - 1)], tb = times[i]
    const f = tb > ta ? (t - ta) / (tb - ta) : 0
    return {
      lngLat: [a.longitude + (b.longitude - a.longitude) * f, a.latitude + (b.latitude - a.latitude) * f] as LngLat,
      time: new Date(t),
      speed: b.speed_kmh ?? a.speed_kmh,
    }
  }, [progress, drive, times, duration])
  const moveRef = useRef(onMove)
  moveRef.current = onMove
  useEffect(() => { moveRef.current(at.lngLat) }, [at])
  const last = useRef(performance.now())
  useEffect(() => {
    if (!playing) return
    let frame = 0
    last.current = performance.now()
    const tick = (now: number) => {
      const dt = now - last.current
      last.current = now
      setProgress((p) => {
        const next = Math.min(1, p + (dt * rate) / duration)
        if (next >= 1) setPlaying(false)
        return next
      })
      frame = requestAnimationFrame(tick)
    }
    frame = requestAnimationFrame(tick)
    return () => cancelAnimationFrame(frame)
  }, [playing, rate, duration])
  return (
    <div className="space-y-3 rounded-card border border-primary/40 bg-surface p-4">
      <div className="flex items-baseline justify-between">
        <span className="font-display text-3xl font-medium">{clock(at.time)}</span>
        <span className="font-display text-3xl font-medium">{at.speed != null ? speed(at.speed, metric) : '—'}</span>
      </div>
      <input type="range" min={0} max={1000} step={1} value={Math.round(progress * 1000)} onChange={(e) => setProgress(Number(e.target.value) / 1000)} className="w-full accent-[var(--accent)]" aria-label="Where in the drive" />
      <div className="flex items-center gap-2">
        <button type="button" onClick={() => { if (progress >= 1) setProgress(0); setPlaying(!playing) }} className="flex h-12 w-12 items-center justify-center rounded-full bg-text text-bg" aria-label={playing ? 'Pause' : 'Play'}>
          {playing ? <Pause size={20} /> : <Play size={20} />}
        </button>
        {[10, 30, 90].map((r) => (
          <button key={r} type="button" onClick={() => setRate(r)} className={`h-10 rounded-pill px-4 text-sm font-semibold ${rate === r ? 'bg-text text-bg' : 'bg-surface-2'}`}>
            {r === 10 ? 'Slow' : r === 30 ? 'Normal' : 'Fast'}
          </button>
        ))}
        <span className="flex-1" />
        <button type="button" onClick={onClose} className="h-10 rounded-pill bg-surface-2 px-4 text-sm font-semibold">Done</button>
      </div>
    </div>
  )
}

function PersonCard({ person, sos, metric, onBack, onDrive, playing, onSince }: {
  person: LivePerson; sos: SafetyEvent | null; metric: boolean; onBack: () => void
  onDrive: (d: DayDrive | null) => void; playing: DayDrive | null; onSince: (d: Date | null) => void
}): ReactElement {
  const today = ymd(new Date())
  const history = useQuery({ queryKey: ['hub', 'history', person.driver.user_id, today], queryFn: () => placesService.history({ userId: person.driver.user_id }, today), retry: false })
  const recent = useQuery({ queryKey: ['hub', 'recent', person.driver.user_id], queryFn: () => familyHubService.recentDrives(person.driver.user_id), retry: false })
  const drives = useMemo(() => (history.data ? splitDrives(history.data, recent.data ?? []) : []), [history.data, recent.data])
  const stops = history.data?.stops ?? []
  const current = useMemo(() => {
    const last = [...stops].sort((a, b) => parseUtc(b.started_at).getTime() - parseUtc(a.started_at).getTime())[0]
    return last && Date.now() - parseUtc(last.ended_at).getTime() < 15 * 60_000 ? last : null
  }, [stops])
  useEffect(() => { onSince(current ? parseUtc(current.started_at) : null) }, [current, onSince])
  const spot = useMemo(() => ({ latitude: person.latitude, longitude: person.longitude }), [person.latitude, person.longitude])
  const where = useStopName(null, spot)
  const live = Date.now() - parseUtc(person.timestamp).getTime() < LIVE_MS
  const driving = live && (person.speed_kmh ?? 0) >= 8
  const headline = driving ? `Driving · ${speed(person.speed_kmh ?? 0, metric)}` : person.at_place ? `At ${person.at_place}` : current?.place_name ? `At ${current.place_name}` : `Near ${where}`
  const [sent, setSent] = useState<string | null>(null)
  const [rang, setRang] = useState(false)
  const items = useMemo(
    () => [
      ...stops.map((s) => ({ t: parseUtc(s.started_at).getTime(), stop: s, drive: null as DayDrive | null })),
      ...drives.map((d) => ({ t: d.start.getTime() + 1, stop: null as HistoryStop | null, drive: d })),
    ].sort((a, b) => b.t - a.t),
    [stops, drives],
  )

  return (
    <div className="space-y-4">
      <div className="flex items-center gap-3">
        <button type="button" onClick={onBack} className="flex h-10 w-10 items-center justify-center rounded-full bg-surface-2" aria-label="Back to everyone">
          <ArrowLeft size={18} />
        </button>
        <Avatar name={person.driver.name} url={person.driver.avatar_url} size={56} ring={sos ? '#e5484d' : undefined} />
        <div className="min-w-0 flex-1">
          <h2 className="truncate text-3xl font-bold">{person.driver.name}</h2>
          <p className="text-sm text-text-mute">Updated {ago(person.timestamp)}</p>
        </div>
        <Battery pct={person.battery_pct} />
      </div>

      {sos ? (
        <div className="flex items-center gap-3 rounded-card bg-danger p-4 text-white">
          <TriangleAlert aria-hidden />
          <div className="flex-1">
            <p className="font-bold">{sos.kind === 'crash' ? 'Possible crash' : 'SOS'} · {ago(sos.created_at)}</p>
            {sos.message ? <p className="text-sm opacity-90">{sos.message}</p> : null}
          </div>
          <a href="tel:911" className="rounded-pill bg-white px-4 py-2 text-sm font-bold text-danger">Call 911</a>
        </div>
      ) : null}

      <div className="flex items-center gap-4 rounded-card border border-border bg-surface p-5">
        <div className="min-w-0 flex-1">
          <p className="flex items-center gap-2 font-display text-2xl font-bold">
            {headline}
            {live ? <span className="h-2.5 w-2.5 rounded-full bg-primary" aria-label="Live" /> : null}
          </p>
          {current && !driving ? <p className="text-text-mute">Since {parseUtc(current.started_at).toLocaleString([], { weekday: 'short', hour: 'numeric', minute: '2-digit' })}</p> : null}
          {!person.at_place ? <p className="text-sm text-text-mute">{where}</p> : null}
        </div>
        <span className="flex h-20 w-20 flex-none items-center justify-center rounded-panel bg-primary/12 text-(--accent-fg)">
          <MapPin size={36} aria-hidden />
        </span>
      </div>

      <div className="grid grid-cols-3 gap-2">
        <a
          href={`https://www.google.com/maps/dir/?api=1&destination=${person.latitude},${person.longitude}`}
          target="_blank" rel="noreferrer"
          className="flex flex-col items-center gap-1 rounded-tile border border-border bg-surface py-3 text-sm font-semibold text-(--accent-fg) hover:bg-surface-2"
        >
          <Navigation size={20} aria-hidden /> Directions
        </a>
        <button type="button" onClick={() => { void familyHubService.ring(person.driver.user_id).then(() => setRang(true)) }} className="flex flex-col items-center gap-1 rounded-tile border border-border bg-surface py-3 text-sm font-semibold text-(--accent-fg) hover:bg-surface-2">
          <Bell size={20} aria-hidden /> {rang ? 'Ringing' : 'Ring phone'}
        </button>
        <Link to="/circles" className="flex flex-col items-center gap-1 rounded-tile border border-border bg-surface py-3 text-sm font-semibold text-(--accent-fg) hover:bg-surface-2">
          <Clock size={20} aria-hidden /> Place alert
        </Link>
      </div>

      <div>
        <p className="mb-2 text-sm font-semibold text-text-mute">Send a nudge</p>
        <div className="flex flex-wrap gap-2">
          {NUDGES.map((n) => (
            <button key={n.kind} type="button" onClick={() => { void familyHubService.nudge(person.driver.user_id, n.kind).then(() => setSent(n.label)) }} className="inline-flex items-center gap-1.5 rounded-pill border border-border bg-surface px-3.5 py-2 text-sm font-semibold hover:bg-surface-2">
              <span aria-hidden>{n.emoji}</span> {n.label}
            </button>
          ))}
        </div>
        {sent ? <p className="mt-2 text-sm text-(--accent-fg)">Sent “{sent}”.</p> : null}
      </div>

      {playing ? <Playback drive={playing} metric={metric} onMove={(at) => window.dispatchEvent(new CustomEvent('hub-playhead', { detail: at }))} onClose={() => onDrive(null)} /> : null}

      <div className="space-y-3">
        <h3 className="font-display text-2xl font-bold">{new Date().toLocaleDateString([], { weekday: 'short', month: 'short', day: 'numeric' })}</h3>
        {history.isLoading ? <p className="text-text-mute">Loading today…</p> : null}
        {history.isError ? <p className="text-text-mute">Today's history isn't shared with you.</p> : null}
        {history.data && items.length === 0 ? <p className="text-text-mute">Nothing yet today.</p> : null}
        {items.map((item) =>
          item.drive ? (
            <DriveCard key={`d${item.t}`} drive={item.drive} metric={metric} active={playing === item.drive} onPlay={() => onDrive(item.drive)} />
          ) : item.stop ? (
            <StopCard key={`s${item.t}`} stop={item.stop} now={item.stop === current} />
          ) : null,
        )}
      </div>

      <Link to={`/driving/${person.driver.user_id}`} className="flex items-center gap-3 rounded-card border border-border bg-surface p-4 hover:bg-surface-2">
        <Gauge className="text-(--accent-fg)" aria-hidden />
        <span className="flex-1 font-semibold">Driving report</span>
        <ChevronRight className="text-text-mute" aria-hidden />
      </Link>
    </div>
  )
}

export default function FamilyMap(): ReactElement {
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const live = useQuery(liveTrackingQuery)
  const people = useMemo(() => live.data?.people ?? [], [live.data])
  const alerts = useQuery({ queryKey: ['hub', 'alerts'], queryFn: () => safetyService.events(24), refetchInterval: 15_000, retry: false })
  const urgent = useMemo(
    () => (alerts.data ?? []).filter((e) => (e.kind === 'sos' || e.kind === 'crash') && !e.resolved_at),
    [alerts.data],
  )
  const sosIds = useMemo(() => new Set(urgent.map((e) => e.user_id)), [urgent])
  const [selectedId, setSelectedId] = useState<number | null>(null)
  const [fitKey, setFitKey] = useState(0)
  const [drive, setDrive] = useState<DayDrive | null>(null)
  const [playhead, setPlayhead] = useState<LngLat | null>(null)
  const [since, setSince] = useState<Date | null>(null)
  const selected = people.find((p) => p.driver.user_id === selectedId) ?? null

  useEffect(() => {
    const on = (e: Event) => setPlayhead((e as CustomEvent<LngLat>).detail)
    window.addEventListener('hub-playhead', on)
    return () => window.removeEventListener('hub-playhead', on)
  }, [])

  const route = useMemo<LngLat[] | null>(() => (drive ? drive.points.map((p) => [p.longitude, p.latitude] as LngLat) : null), [drive])
  const close = () => { setSelectedId(null); setDrive(null); setPlayhead(null); setSince(null); setFitKey((k) => k + 1) }

  return (
    <div className="flex h-[calc(100vh-63px)] min-h-[560px] flex-col-reverse md:flex-row">
      <aside className="h-[55%] w-full overflow-y-auto border-border bg-bg p-5 md:h-full md:w-[440px] md:flex-none md:border-r">
        {selected ? (
          <PersonCard
            person={selected}
            sos={urgent.find((e) => e.user_id === selected.driver.user_id) ?? null}
            metric={metric}
            onBack={close}
            playing={drive}
            onDrive={(d) => { setDrive(d); if (!d) setPlayhead(null) }}
            onSince={setSince}
          />
        ) : (
          <div className="space-y-4">
            <div className="flex items-center justify-between">
              <h1 className="text-3xl font-bold">Family</h1>
              <button type="button" onClick={() => setFitKey((k) => k + 1)} className="inline-flex items-center gap-1.5 rounded-pill bg-surface-2 px-3 py-2 text-sm font-semibold" title="Show everyone">
                <Maximize2 size={15} aria-hidden /> Show everyone
              </button>
            </div>
            {urgent.map((e) => (
              <button key={e.id} type="button" onClick={() => setSelectedId(e.user_id)} className="flex w-full items-center gap-3 rounded-card bg-danger p-4 text-left text-white">
                <TriangleAlert aria-hidden />
                <span className="flex-1 font-bold">{e.name} {e.kind === 'crash' ? 'may have crashed' : 'needs help'} · {ago(e.created_at)}</span>
              </button>
            ))}
            {live.isLoading ? <p className="text-text-mute">Loading…</p> : null}
            {live.data && people.length === 0 ? <p className="text-text-mute">No one is sharing their location yet. Set up the iPhone app or <Link className="text-(--accent-fg) underline" to="/track">share from this browser</Link>.</p> : null}
            <div className="space-y-2">
              {people.map((p) => {
                const isLive = Date.now() - parseUtc(p.timestamp).getTime() < LIVE_MS
                const drivingNow = isLive && (p.speed_kmh ?? 0) >= 8
                return (
                  <button key={p.driver.user_id} type="button" onClick={() => { setDrive(null); setSelectedId(p.driver.user_id) }} className="flex w-full items-center gap-3 rounded-card border border-border bg-surface p-3 text-left hover:bg-surface-2">
                    <Avatar name={p.driver.name} url={p.driver.avatar_url} size={48} ring={sosIds.has(p.driver.user_id) ? '#e5484d' : undefined} />
                    <span className="min-w-0 flex-1">
                      <span className="block font-semibold">{p.driver.name}</span>
                      <span className="block truncate text-sm text-text-mute">
                        {drivingNow ? `Driving · ${speed(p.speed_kmh ?? 0, metric)}` : p.at_place ? `At ${p.at_place}` : `Updated ${ago(p.timestamp)}`}
                      </span>
                    </span>
                    <Battery pct={p.battery_pct} />
                  </button>
                )
              })}
            </div>
            <Link to="/places" className="flex items-center gap-3 rounded-card border border-border bg-surface p-4 hover:bg-surface-2">
              <MapPin className="text-(--accent-fg)" aria-hidden />
              <span className="flex-1 font-semibold">Places</span>
              <ChevronRight className="text-text-mute" aria-hidden />
            </Link>
          </div>
        )}
      </aside>
      <div className="relative h-[45%] flex-1 md:h-full">
        <HubMap
          people={people}
          selectedId={selectedId}
          selectedNote={since ? `here for\n${length(since, new Date())}` : null}
          sosIds={sosIds}
          onSelect={(p) => { setDrive(null); setSelectedId(p.driver.user_id) }}
          route={route}
          routeAt={playhead}
          fitKey={fitKey}
        />
      </div>
    </div>
  )
}
