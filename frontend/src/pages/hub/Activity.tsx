/**
 * Activity, like the app's tab: the family's weekly driving report. A week
 * picker, the family score, the week's driving moments, and a leaderboard
 * that opens each person's driving page.
 */
import { useState, type ReactElement } from 'react'
import { Link } from 'react-router-dom'
import { useQuery } from '@tanstack/react-query'
import { ChevronRight, Gauge, OctagonAlert, Smartphone, Zap } from 'lucide-react'
import familyHubService, { type FamilyDriver } from '../../services/familyHubService'
import { useAccountUnitPreference } from '../../hooks/useUnitPreference'
import { Avatar } from './FamilyMap'
import { distance, speed } from './hubFormat'

function weekLabel(n: number): string {
  if (n === 0) return 'This Week'
  if (n === 1) return 'Last Week'
  const now = new Date()
  const day = (now.getDay() + 6) % 7
  const start = new Date(now.getFullYear(), now.getMonth(), now.getDate() - day - n * 7)
  const end = new Date(start.getFullYear(), start.getMonth(), start.getDate() + 6)
  const f = (d: Date) => d.toLocaleDateString([], { month: 'short', day: 'numeric' })
  return `${f(start)} – ${end.getMonth() === start.getMonth() ? end.getDate() : f(end)}`
}

function Ring({ score, size = 120, stroke = 10 }: { score: number | null; size?: number; stroke?: number }): ReactElement {
  const r = (size - stroke) / 2
  const c = 2 * Math.PI * r
  const value = Math.max(0, Math.min(100, score ?? 0))
  const color = score == null ? 'var(--color-text-faint)' : score >= 80 ? 'var(--accent-solid)' : score >= 70 ? '#f0a53a' : 'var(--color-danger)'
  return (
    <span className="relative inline-flex flex-none items-center justify-center" style={{ width: size, height: size }}>
      <svg width={size} height={size} className="-rotate-90">
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke="var(--color-hair)" strokeWidth={stroke} />
        <circle cx={size / 2} cy={size / 2} r={r} fill="none" stroke={color} strokeWidth={stroke} strokeLinecap="round"
          strokeDasharray={c} strokeDashoffset={c * (1 - value / 100)} />
      </svg>
      <span className="absolute font-display font-bold" style={{ fontSize: size * 0.3 }}>{score ?? '–'}</span>
    </span>
  )
}

function label(score: number | null): { text: string; tone: string } {
  if (score == null) return { text: 'No drives', tone: 'bg-surface-2 text-text-mute' }
  if (score >= 90) return { text: 'Top Score', tone: 'bg-(--accent-soft) text-(--accent-fg)' }
  if (score >= 80) return { text: 'Steady Driver', tone: 'bg-(--accent-soft) text-(--accent-fg)' }
  return { text: 'Needs Caution', tone: 'bg-danger/15 text-danger' }
}

function Metric({ icon: Icon, title, value, detail, tag, warn }: {
  icon: typeof Gauge; title: string; value: string; detail: string; tag: string; warn: boolean
}): ReactElement {
  return (
    <div className="flex gap-3 rounded-card border border-hair bg-surface p-4">
      <span className="flex h-11 w-11 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)">
        <Icon size={20} aria-hidden />
      </span>
      <div className="min-w-0">
        <p className="text-sm text-text-mute">{title}</p>
        <p className="text-xl font-bold">{value}</p>
        <p className="text-xs text-text-mute">{detail}</p>
        <span className={`mt-2 inline-block rounded-pill px-2.5 py-1 text-xs font-semibold ${warn ? 'bg-[#f0a53a]/15 text-[#b8741a]' : 'bg-(--accent-soft) text-(--accent-fg)'}`}>{tag}</span>
      </div>
    </div>
  )
}

export default function Activity(): ReactElement {
  const [weeksAgo, setWeeksAgo] = useState(0)
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const week = useQuery({ queryKey: ['hub', 'week', weeksAgo], queryFn: () => familyHubService.week(weeksAgo), retry: false })
  const people: FamilyDriver[] = [...(week.data?.people ?? [])].sort((a, b) => (b.score ?? -1) - (a.score ?? -1))
  const active = people.filter((p) => p.drives > 0)
  const scored = active.filter((p) => p.score != null)
  const familyScore = scored.length ? Math.round(scored.reduce((s, p) => s + (p.score ?? 0), 0) / scored.length) : null
  const sum = (f: (p: FamilyDriver) => number) => people.reduce((s, p) => s + f(p), 0)
  const speedingMin = Math.round(sum((p) => p.speeding_seconds) / 60)
  const phoneMin = Math.round(sum((p) => p.phone_seconds) / 60)
  const accels = sum((p) => p.rapid_accels)
  const brakes = sum((p) => p.hard_brakes)
  const fastest = [...people].sort((a, b) => b.max_speed_kmh - a.max_speed_kmh)[0]
  const focused = active.length ? Math.round((active.filter((p) => p.phone_seconds === 0).length / active.length) * 100) : 100

  return (
    <div className="mx-auto max-w-5xl space-y-6 px-4 py-6 md:px-8">
      <header>
        <p className="text-sm font-semibold text-(--accent-fg)">Your family</p>
        <h1 className="text-3xl font-bold md:text-4xl">Family Weekly Report</h1>
      </header>

      <div className="-mx-4 flex gap-2 overflow-x-auto px-4 pb-1 md:mx-0 md:px-0">
        {[0, 1, 2, 3].map((n) => (
          <button key={n} type="button" onClick={() => setWeeksAgo(n)}
            className={`h-10 flex-none rounded-pill px-4 text-sm font-semibold transition-colors ${weeksAgo === n ? 'bg-[#1c2b45] text-white' : 'bg-surface-2 text-text'}`}>
            {weekLabel(n)}
          </button>
        ))}
      </div>

      {week.isError ? (
        <p className="rounded-card border border-hair bg-surface p-6 text-text-mute">Couldn't load the driving report.</p>
      ) : (
        <>
          <section className="flex flex-col items-center gap-5 rounded-card border border-(--accent-line) bg-(--accent-soft) p-5 sm:flex-row">
            <Ring score={familyScore} />
            <div className="min-w-0 flex-1 space-y-2 text-center sm:text-left">
              <h2 className="text-2xl font-bold">Family Driving Overview</h2>
              <p className="text-text-mute">Average family score</p>
              <p className="inline-block rounded-row border border-hair bg-surface px-3 py-1.5 text-sm">
                {active.length} active {active.length === 1 ? 'driver' : 'drivers'} • {sum((p) => p.drives)} total drives • {distance(sum((p) => p.distance_km), metric)}
              </p>
              <p className="rounded-row bg-surface/60 px-3 py-1.5 text-sm text-(--accent-fg)">✓ {focused}% of drivers stayed fully focused</p>
            </div>
          </section>

          <section className="space-y-3">
            <div>
              <h2 className="text-2xl font-bold">Weekly Driving Metrics</h2>
              <p className="text-text-mute">Across all {people.length} drivers</p>
            </div>
            <div className="grid gap-3 sm:grid-cols-2">
              <Metric icon={Gauge} title="Speeding" value={`${speedingMin} min`}
                detail={fastest && fastest.max_speed_kmh > 0 ? `Top speed: ${speed(fastest.max_speed_kmh, metric)} (${fastest.name.split(' ')[0]})` : 'No speeding'}
                tag={speedingMin === 0 ? 'None' : speedingMin < 10 ? 'Minor alert' : 'Watch this'} warn={speedingMin > 0} />
              <Metric icon={Smartphone} title="Phone Distraction" value={`${phoneMin} min`} detail={`Across ${sum((p) => p.drives)} drives`}
                tag={phoneMin === 0 ? 'Great focus' : phoneMin < 5 ? 'Good focus' : 'Distracted'} warn={phoneMin >= 5} />
              <Metric icon={Zap} title="Rapid Accelerations" value={`${accels}`} detail="Sudden bursts of speed"
                tag={accels <= 3 ? 'Low occurrence' : 'Moderate'} warn={accels > 3} />
              <Metric icon={OctagonAlert} title="Hard Braking" value={`${brakes} ${brakes === 1 ? 'event' : 'events'}`} detail="Sudden stops"
                tag={brakes <= 3 ? 'Low occurrence' : 'Moderate'} warn={brakes > 3} />
            </div>
          </section>

          <section className="space-y-3">
            <div>
              <h2 className="text-2xl font-bold">Driver Leaderboard</h2>
              <p className="text-text-mute">{people.length} {people.length === 1 ? 'member' : 'members'}</p>
            </div>
            <div className="space-y-3">
              {people.map((p) => {
                const tag = label(p.score)
                const alerts = p.hard_brakes + p.rapid_accels + Math.ceil(p.speeding_seconds / 60) + Math.ceil(p.phone_seconds / 60)
                return (
                  <Link key={p.user_id} to={`/driving/${p.user_id}`}
                    className="flex items-center gap-4 rounded-card border border-hair bg-surface p-4 transition-colors hover:bg-surface-2">
                    <Avatar name={p.name} url={p.avatar_url} size={52} />
                    <div className="min-w-0 flex-1">
                      <p className="truncate text-lg font-bold">{p.name}</p>
                      <p className="truncate text-sm text-text-mute">
                        {p.drives} drives • {distance(p.distance_km, metric)} • {alerts} alerts{p.max_speed_kmh > 0 ? ` (max ${speed(p.max_speed_kmh, metric)})` : ''}
                      </p>
                    </div>
                    <div className="flex flex-none flex-col items-center gap-1">
                      <Ring score={p.score} size={48} stroke={5} />
                      <span className={`rounded-pill px-2.5 py-0.5 text-xs font-semibold ${tag.tone}`}>{tag.text}</span>
                    </div>
                    <ChevronRight size={18} className="flex-none text-text-faint" aria-hidden />
                  </Link>
                )
              })}
              {week.isLoading ? <p className="text-text-mute">Loading…</p> : null}
              {!week.isLoading && people.length === 0 ? <p className="rounded-card border border-hair bg-surface p-6 text-text-mute">No drives yet this week.</p> : null}
            </div>
          </section>
        </>
      )}
    </div>
  )
}
