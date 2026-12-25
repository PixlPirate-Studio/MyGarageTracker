/**
 * Safety on the website: the family's open SOS and crash alerts (where, the
 * address, directions, "I'm on my way", call 911), and the family's
 * notification switches as cards, like the app. Sending an SOS is only in
 * the phone app.
 */
import { useEffect, useState, type ReactElement } from 'react'
import { Link } from 'react-router-dom'
import { useQuery, useQueryClient } from '@tanstack/react-query'
import { Battery, Bell, Car, CloudLightning, MapPin, Moon, PawPrint, Plane, Hand, Siren, Timer, TriangleAlert } from 'lucide-react'
import safetyService, { type SafetyEvent } from '../../services/safetyService'
import familyHubService, { spotName, type AlertSettings } from '../../services/familyHubService'
import { useAuth } from '../../contexts/AuthContext'
import { Avatar } from './FamilyMap'
import { ago } from './hubFormat'
import HomeAssistantCard from './HomeAssistantCard'

function AlertCard({ event, mine }: { event: SafetyEvent; mine: boolean }): ReactElement {
  const [address, setAddress] = useState<string | null>(null)
  const [coming, setComing] = useState(false)
  const client = useQueryClient()
  useEffect(() => {
    if (event.latitude == null || event.longitude == null) return
    void spotName(event.latitude, event.longitude).then((r) => setAddress(r.address ?? r.name))
  }, [event.latitude, event.longitude])
  const first = event.name.split(' ')[0]
  return (
    <div className="overflow-hidden rounded-card border border-danger/40 bg-surface">
      <div className="flex items-center gap-4 bg-danger p-5 text-white">
        <Avatar name={event.name} url={event.avatar_url} size={64} ring="#fff" />
        <div>
          <p className="font-display text-2xl font-bold">{event.kind === 'crash' ? `${first} may have been in a crash` : `${first} needs help`}</p>
          <p className="opacity-90">Sent {ago(event.created_at)}</p>
        </div>
      </div>
      <div className="space-y-3 p-5">
        {address ? <p className="flex items-center gap-2 text-lg font-bold"><MapPin size={18} className="text-(--accent-fg)" /> {address}</p> : null}
        {event.message ? <p className="text-text-mute">{event.message}</p> : null}
        <div className="grid gap-2 sm:grid-cols-3">
          {event.latitude != null ? (
            <a href={`https://www.google.com/maps/dir/?api=1&destination=${event.latitude},${event.longitude}`} target="_blank" rel="noreferrer" className="flex h-12 items-center justify-center rounded-pill bg-(--accent-solid) font-bold text-(--accent-on-solid)">Directions</a>
          ) : null}
          {mine ? (
            <button type="button" onClick={() => { void safetyService.imOk(event.id).then(() => client.invalidateQueries({ queryKey: ['hub', 'alerts'] })) }} className="flex h-12 items-center justify-center rounded-pill bg-(--accent-solid) font-bold text-(--accent-on-solid)">I'm safe</button>
          ) : (
            <button type="button" disabled={coming} onClick={() => { void familyHubService.nudge(event.user_id, 'on_my_way').then(() => setComing(true)) }} className="flex h-12 items-center justify-center rounded-pill bg-[#2f5fc4] font-bold text-white disabled:opacity-80">
              {coming ? `${first} sees you're coming` : "I'm on my way"}
            </button>
          )}
          <a href="tel:911" className="flex h-12 items-center justify-center rounded-pill bg-danger font-bold text-white">Call 911</a>
        </div>
      </div>
    </div>
  )
}

const SWITCHES: { group: string; rows: { key: keyof AlertSettings; title: string; detail: string; icon: typeof Bell; important?: boolean }[] }[] = [
  { group: 'Places', rows: [
    { key: 'notify_place_alerts', title: 'Arriving and leaving', detail: 'When someone gets to or leaves a saved place', icon: MapPin },
    { key: 'notify_arrival_alerts', title: 'Place alerts', detail: "When someone isn't somewhere by a set time, like school by 8:00", icon: Timer },
  ] },
  { group: 'Family', rows: [
    { key: 'notify_safety_alerts', title: 'SOS and crash alerts', detail: 'When someone needs help or may have crashed', icon: TriangleAlert, important: true },
    { key: 'notify_low_battery', title: 'Low battery', detail: "When someone's phone battery is low", icon: Battery },
    { key: 'notify_inactivity', title: 'Phone gone quiet', detail: "When someone's phone stops checking in for hours", icon: Moon },
    { key: 'notify_drive_completed', title: 'Completed drives', detail: 'When someone finishes a drive', icon: Car },
    { key: 'notify_weather_alerts', title: 'Severe weather', detail: 'National Weather Service warnings where your family is', icon: CloudLightning },
    { key: 'notify_flights', title: 'Flight landings', detail: "When someone's flight lands", icon: Plane },
  ] },
  { group: 'Pets and nudges', rows: [
    { key: 'notify_pet_routines', title: 'Pet reminders', detail: 'Walks, meals and medicine at their times', icon: PawPrint },
    { key: 'nudges_enabled', title: 'Nudges', detail: 'Slow down, Love you, Pick me up and Be safe', icon: Hand },
  ] },
]

function NotificationCards(): ReactElement {
  const { isAdmin } = useAuth()
  const settings = useQuery({ queryKey: ['hub', 'alert-settings'], queryFn: () => familyHubService.alertSettings(), retry: false })
  const [local, setLocal] = useState<AlertSettings | null>(null)
  const [error, setError] = useState<string | null>(null)
  const current = local ?? settings.data ?? null
  function flip(key: keyof AlertSettings, on: boolean) {
    if (!current) return
    const next = { ...current, [key]: on }
    setLocal(next)
    familyHubService.saveAlertSettings(next).then(setLocal).catch(() => setError('Only an admin can change these.'))
  }
  if (!current) return <p className="text-text-mute">Loading…</p>
  return (
    <div className="space-y-6">
      {SWITCHES.map((g) => (
        <section key={g.group}>
          <h3 className="mb-2 font-display text-xl font-bold">{g.group}</h3>
          <div className="divide-y divide-border overflow-hidden rounded-card border border-border bg-surface">
            {g.rows.map((r) => {
              const Icon = r.icon
              const on = Boolean(current[r.key])
              return (
                <label key={r.key} className="flex cursor-pointer items-center gap-4 px-5 py-4">
                  <span className={`flex h-11 w-11 flex-none items-center justify-center rounded-icon ${r.important ? 'bg-danger/12 text-danger' : 'bg-primary/12 text-(--accent-fg)'}`}>
                    <Icon size={20} aria-hidden />
                  </span>
                  <span className="min-w-0 flex-1">
                    <span className="block font-bold">{r.title}</span>
                    <span className="block text-sm text-text-mute">{r.detail}</span>
                  </span>
                  <input type="checkbox" role="switch" checked={on} disabled={!isAdmin} onChange={(e) => flip(r.key, e.target.checked)} className="h-6 w-11 cursor-pointer appearance-none rounded-full bg-toggle-track-off transition checked:bg-primary disabled:opacity-50 relative before:absolute before:top-0.5 before:left-0.5 before:h-5 before:w-5 before:rounded-full before:bg-toggle-knob before:transition checked:before:translate-x-5" />
                </label>
              )
            })}
          </div>
        </section>
      ))}
      <p className="text-sm text-text-mute">{isAdmin ? 'These are for the whole family server: turning one off turns it off for everyone.' : 'An admin can change these.'}</p>
      {error ? <p className="text-sm font-semibold text-danger">{error}</p> : null}
    </div>
  )
}

export default function Safety(): ReactElement {
  const { user } = useAuth()
  const alerts = useQuery({ queryKey: ['hub', 'alerts'], queryFn: () => safetyService.events(24), refetchInterval: 15_000, retry: false })
  const open = (alerts.data ?? []).filter((e) => (e.kind === 'sos' || e.kind === 'crash') && !e.resolved_at)
  return (
    <div className="mx-auto max-w-6xl px-4 py-8">
      <h1 className="mb-6 text-4xl font-bold">Safety</h1>
      <div className="grid gap-8 lg:grid-cols-2">
        <div className="space-y-8">
          <section className="space-y-3">
            <h2 className="text-2xl font-bold">Open alerts</h2>
            {open.length === 0 ? <p className="rounded-card border border-border bg-surface p-5 text-text-mute">No one needs help right now.</p> : null}
            {open.map((e) => <AlertCard key={e.id} event={e} mine={e.user_id === user?.id} />)}
            <Link to="/map" className="flex items-center gap-3 rounded-card border border-border bg-surface p-4 hover:bg-surface-2">
              <Siren className="text-(--accent-fg)" aria-hidden />
              <span className="flex-1 font-semibold">See everyone on the family map</span>
            </Link>
          </section>
        </div>
        <div className="space-y-8">
          <section className="space-y-3">
            <h2 className="text-2xl font-bold">Notifications</h2>
            <NotificationCards />
          </section>
          <section className="space-y-3">
            <h2 className="text-2xl font-bold">Smart home</h2>
            <HomeAssistantCard />
          </section>
        </div>
      </div>
    </div>
  )
}
