/**
 * One person's driving, like the app's report: a week picker, tiles for each
 * kind of event with a trend arrow, a four-week chart, and that week's drives
 * by day (click one to play it back on a map).
 */
import { useMemo, useState, type ReactElement } from 'react'
import { Link, useParams } from 'react-router-dom'
import { useQueries, useQuery } from '@tanstack/react-query'
import { ArrowDownRight, ArrowLeft, ArrowRight, ArrowUpRight, ChevronLeft, ChevronRight } from 'lucide-react'
import { Bar, BarChart, Cell, LabelList, ResponsiveContainer, XAxis, YAxis } from 'recharts'
import familyHubService, { splitDrives, ymd, type FamilyDriver } from '../../services/familyHubService'
import { placesService } from '../../services/placesService'
import { useAccountUnitPreference } from '../../hooks/useUnitPreference'
import { DriveCard, Avatar } from './FamilyMap'
import { distance, speed } from './hubFormat'
import HubMap, { type LngLat } from './HubMap'
import type { DayDrive } from '../../services/familyHubService'

type Metric = 'drives' | 'speeding' | 'phone' | 'accel' | 'braking'
const METRICS: { id: Metric; label: string; chart: string }[] = [
  { id: 'drives', label: 'All drives', chart: 'Number of drives' },
  { id: 'speeding', label: 'Speeding', chart: 'Minutes speeding' },
  { id: 'phone', label: 'Phone use', chart: 'Minutes on the phone while driving' },
  { id: 'accel', label: 'Fast starts', chart: 'Fast starts' },
  { id: 'braking', label: 'Hard braking', chart: 'Hard braking' },
]

function value(m: Metric, p: FamilyDriver | undefined): number {
  if (!p) return 0
  switch (m) {
    case 'drives': return p.drives
    case 'speeding': return Math.round(p.speeding_seconds / 60)
    case 'phone': return Math.round(p.phone_seconds / 60)
    case 'accel': return p.rapid_accels
    case 'braking': return p.hard_brakes
  }
}

/** Monday to Sunday, weeks ago. */
function week(n: number): { start: Date; end: Date } {
  const now = new Date()
  const day = (now.getDay() + 6) % 7
  const start = new Date(now.getFullYear(), now.getMonth(), now.getDate() - day - n * 7)
  const end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 7)
  return { start, end }
}

function weekName(n: number): string {
  return n === 0 ? 'This week' : n === 1 ? 'Last week' : `${n} weeks ago`
}

function weekDetail(n: number): string {
  const { start, end } = week(n)
  const f = (d: Date) => d.toLocaleDateString([], { month: 'short', day: 'numeric' })
  return n === 0 ? `Since ${start.toLocaleDateString([], { weekday: 'short', month: 'short', day: 'numeric' })}` : `${f(start)} – ${f(new Date(end.getTime() - 86400000))}`
}

export default function DrivingReport(): ReactElement {
  const { userId } = useParams()
  const id = Number(userId)
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const [selected, setSelected] = useState(0)
  const [kind, setKind] = useState<Metric>('drives')
  const [playing, setPlaying] = useState<DayDrive | null>(null)

  const weeks = useQueries({
    queries: [0, 1, 2, 3].map((n) => ({ queryKey: ['hub', 'week', n], queryFn: () => familyHubService.week(n), retry: false })),
  })
  const person = (n: number) => weeks[n]?.data?.people.find((p) => p.user_id === id)
  const me = person(selected) ?? person(0)
  const recent = useQuery({ queryKey: ['hub', 'recent', id], queryFn: () => familyHubService.recentDrives(id), retry: false })

  const days = useMemo(() => {
    const { start, end } = week(selected)
    const out: string[] = []
    for (let d = new Date(start); d < end && d <= new Date(); d.setDate(d.getDate() + 1)) out.push(ymd(d))
    return out.reverse()
  }, [selected])
  const histories = useQueries({
    queries: days.map((day) => ({ queryKey: ['hub', 'history', id, day], queryFn: () => placesService.history({ userId: id }, day), retry: false })),
  })

  const chart = [3, 2, 1, 0].map((n) => ({
    n,
    label: n === 0 ? 'This week' : n === 1 ? 'Last week' : `${week(n).start.getMonth() + 1}/${week(n).start.getDate()}`,
    value: value(kind, person(n)),
  }))
  const firstName = me?.name.split(' ')[0] ?? 'Their'

  return (
    <div className="mx-auto max-w-6xl px-4 py-8">
      <Link to="/map" className="mb-4 inline-flex items-center gap-1.5 text-sm font-semibold text-(--accent-fg)"><ArrowLeft size={16} /> Family map</Link>
      <div className="grid gap-8 lg:grid-cols-[minmax(0,1fr)_420px]">
        <div className="space-y-6">
          <div className="flex items-center gap-5">
            <Avatar name={me?.name ?? '?'} url={me?.avatar_url ?? null} size={84} />
            <div>
              <h1 className="text-4xl font-bold">{firstName}'s Driving</h1>
              <p className="text-lg font-semibold text-text-dim">
                {distance(me?.distance_km ?? 0, metric)} · Top speed {speed(me?.max_speed_kmh ?? 0, metric)}
                {me?.score != null ? ` · Score ${me.score}` : ''}
              </p>
            </div>
          </div>

          <div className="flex items-center gap-3">
            <button type="button" disabled={selected >= 3} onClick={() => setSelected(selected + 1)} className="flex h-11 w-11 items-center justify-center rounded-full border border-border bg-surface disabled:opacity-40" aria-label="Earlier week"><ChevronLeft /></button>
            <div className="flex-1 rounded-pill border border-border bg-surface px-5 py-2 text-center">
              <p className="font-bold">{weekName(selected)}</p>
              <p className="text-sm text-text-mute">{weekDetail(selected)}</p>
            </div>
            <button type="button" disabled={selected === 0} onClick={() => setSelected(selected - 1)} className="flex h-11 w-11 items-center justify-center rounded-full border border-border bg-surface disabled:opacity-40" aria-label="Later week"><ChevronRight /></button>
            <select value={selected} onChange={(e) => setSelected(Number(e.target.value))} className="h-11 rounded-pill border border-border bg-surface px-4 text-sm font-semibold" aria-label="Pick a week">
              {[0, 1, 2, 3].map((n) => <option key={n} value={n}>{weekName(n)}</option>)}
            </select>
          </div>

          <div className="grid grid-cols-2 gap-3 sm:grid-cols-3 xl:grid-cols-5">
            {METRICS.map((m) => {
              const now = value(m.id, person(selected))
              const before = value(m.id, person(selected + 1))
              const Arrow = now < before ? ArrowDownRight : now > before ? ArrowUpRight : ArrowRight
              const on = kind === m.id
              return (
                <button key={m.id} type="button" onClick={() => setKind(m.id)} className={`rounded-panel border p-4 text-left transition ${on ? 'border-primary bg-(--accent-solid) text-(--accent-on-solid)' : 'border-border bg-surface hover:bg-surface-2'}`}>
                  <p className="font-semibold">{m.label}</p>
                  <p className="mt-2 flex items-center gap-2">
                    <Arrow size={20} className={on ? '' : now < before ? 'text-(--accent-fg)' : now > before && m.id !== 'drives' ? 'text-danger' : 'text-text-mute'} aria-hidden />
                    <span className="font-display text-3xl font-medium">{now}</span>
                  </p>
                </button>
              )
            })}
          </div>

          <div className="rounded-card border border-border bg-surface p-5">
            <p className="mb-3 text-sm font-semibold text-text-mute">{METRICS.find((m) => m.id === kind)?.chart}</p>
            <div className="h-64">
              <ResponsiveContainer width="100%" height="100%">
                <BarChart data={chart} margin={{ top: 24, right: 8, left: -16, bottom: 0 }}>
                  <XAxis dataKey="label" tickLine={false} axisLine={false} />
                  <YAxis allowDecimals={false} tickLine={false} axisLine={false} />
                  <Bar dataKey="value" radius={[12, 12, 12, 12]} animationDuration={800} onClick={(d) => setSelected((d as unknown as { n: number }).n)}>
                    {chart.map((c) => <Cell key={c.n} fill={c.n === selected ? 'var(--accent)' : 'color-mix(in oklab, var(--accent) 25%, transparent)'} cursor="pointer" />)}
                    <LabelList dataKey="value" position="top" className="fill-current text-sm font-semibold" />
                  </Bar>
                </BarChart>
              </ResponsiveContainer>
            </div>
          </div>

          <div className="space-y-6">
            {histories.every((h) => h.isFetched) && histories.every((h) => !h.data || splitDrives(h.data).length === 0) ? (
              <p className="text-text-mute">No drives this week.</p>
            ) : null}
            {days.map((day, i) => {
              const data = histories[i]?.data
              const drives = data ? splitDrives(data, recent.data ?? []) : []
              if (!drives.length) return null
              return (
                <section key={day} className="space-y-3">
                  <h2 className="text-2xl font-bold">{new Date(`${day}T12:00:00`).toLocaleDateString([], { weekday: 'short', month: 'short', day: 'numeric' })}</h2>
                  <div className="grid gap-3 sm:grid-cols-2">
                    {drives.map((d) => <DriveCard key={d.start.getTime()} drive={d} metric={metric} active={playing === d} onPlay={() => setPlaying(d)} />)}
                  </div>
                </section>
              )
            })}
          </div>
        </div>

        <div className="lg:sticky lg:top-24 lg:h-[calc(100vh-8rem)]">
          <div className="h-80 overflow-hidden rounded-card border border-border lg:h-full">
            <HubMap
              people={[]}
              selectedId={null}
              sosIds={new Set()}
              onSelect={() => undefined}
              route={playing ? playing.points.map((p) => [p.longitude, p.latitude] as LngLat) : null}
              routeAt={null}
              fitKey={0}
            />
          </div>
          {!playing ? <p className="mt-2 text-center text-sm text-text-mute">Click a drive to see it on the map.</p> : null}
        </div>
      </div>
    </div>
  )
}
