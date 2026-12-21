/**
 * Circles and alerts (GarageTracker): groups of people who see each other
 * (Family, Friends...), and which safety alerts the server sends.
 */
import { useCallback, useEffect, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { Plus, Trash2, UserMinus, Users } from 'lucide-react'
import { PageHeader, Card, Button, useConfirm } from '../components/ui'
import { profileService, type Person } from '../services/profileService'
import { safetyService, type Circle, type SafetySettings } from '../services/safetyService'
import { withBase } from '../utils/basePath'
import { useAccountUnitPreference } from '../hooks/useUnitPreference'
import { UnitConverter } from '../utils/units'

const KM_PER_MILE = UnitConverter.MILES_TO_KM

export default function Circles(): ReactElement {
  const confirm = useConfirm()
  const { system } = useAccountUnitPreference()
  const metric = system === 'metric'
  const [circles, setCircles] = useState<Circle[]>([])
  const [people, setPeople] = useState<Person[]>([])
  const [settings, setSettings] = useState<SafetySettings | null>(null)
  const [newName, setNewName] = useState('')
  const [adding, setAdding] = useState<Record<number, string>>({})

  const load = useCallback(async (): Promise<void> => {
    try {
      const [c, p, s] = await Promise.all([
        safetyService.circles(),
        profileService.listPeople(),
        safetyService.settings(),
      ])
      setCircles(c)
      setPeople(p)
      setSettings(s)
    } catch {
      toast.error('Could not load circles. Is sign-in turned on?')
    }
  }, [])

  useEffect(() => {
    void load()
  }, [load])

  const create = async (): Promise<void> => {
    const name = newName.trim()
    if (!name) return
    try {
      const made = await safetyService.createCircle(name)
      setCircles((prev) => [...prev, made])
      setNewName('')
    } catch {
      toast.error('Could not make that circle')
    }
  }

  const replace = (updated: Circle): void => setCircles((prev) => prev.map((c) => (c.id === updated.id ? updated : c)))

  const add = async (circle: Circle): Promise<void> => {
    const userId = Number(adding[circle.id])
    if (!userId) return
    try {
      replace(await safetyService.addMember(circle.id, userId))
      setAdding((prev) => ({ ...prev, [circle.id]: '' }))
    } catch {
      toast.error('Could not add them')
    }
  }

  const removeMember = async (circle: Circle, userId: number): Promise<void> => {
    try {
      replace(await safetyService.removeMember(circle.id, userId))
    } catch {
      toast.error('Could not remove them')
    }
  }

  const remove = async (circle: Circle): Promise<void> => {
    const ok = await confirm({ message: `Delete the "${circle.name}" circle?`, confirmLabel: 'Delete' })
    if (!ok) return
    try {
      await safetyService.deleteCircle(circle.id)
      setCircles((prev) => prev.filter((c) => c.id !== circle.id))
    } catch {
      toast.error('Could not delete it')
    }
  }

  const saveSettings = async (next: SafetySettings): Promise<void> => {
    setSettings(next)
    try {
      setSettings(await safetyService.saveSettings(next))
      toast.success('Alerts saved')
    } catch {
      toast.error('Only an admin can change alerts')
      void load()
    }
  }

  const speedShown = settings ? Math.round(metric ? settings.speed_alert_kmh : settings.speed_alert_kmh / KM_PER_MILE) : 0
  const speedChoices = metric ? [0, 100, 110, 120, 130, 140] : [0, 65, 70, 75, 80, 85, 90]

  return (
    <div className="mx-auto max-w-3xl space-y-6 px-4 py-6">
      <PageHeader title="Circles and alerts" />

      <Card>
        <div className="space-y-4 p-6">
          <div>
            <h2 className="text-lg font-semibold text-garage-text">Circles</h2>
            <p className="text-sm text-garage-text-muted">
              People only see the people in their circles, like Family or Friends. With no circles, everyone on this
              server sees everyone.
            </p>
          </div>

          {circles.map((circle) => {
            const outside = people.filter((p) => !circle.members.some((m) => m.user_id === p.user_id))
            return (
              <div key={circle.id} className="space-y-3 rounded-lg border border-garage-border bg-garage-bg p-4">
                <div className="flex items-center gap-2">
                  <Users aria-hidden="true" className="h-5 w-5 text-garage-text-muted" />
                  <h3 className="flex-1 font-semibold text-garage-text">{circle.name}</h3>
                  <button
                    type="button"
                    onClick={() => void remove(circle)}
                    aria-label={`Delete ${circle.name}`}
                    className="rounded p-2 text-danger hover:bg-danger/20"
                  >
                    <Trash2 className="h-4 w-4" />
                  </button>
                </div>
                <ul className="space-y-1">
                  {circle.members.map((m) => (
                    <li key={m.user_id} className="flex items-center gap-3">
                      {m.avatar_url ? (
                        <img src={withBase(m.avatar_url)} alt="" className="h-8 w-8 rounded-full object-cover" />
                      ) : (
                        <span className="flex h-8 w-8 items-center justify-center rounded-full bg-primary/20 text-xs font-semibold text-garage-text">
                          {m.name.slice(0, 1).toUpperCase()}
                        </span>
                      )}
                      <span className="flex-1 text-sm text-garage-text">{m.name}</span>
                      <button
                        type="button"
                        onClick={() => void removeMember(circle, m.user_id)}
                        aria-label={`Take ${m.name} out of ${circle.name}`}
                        className="rounded p-2 text-garage-text-muted hover:bg-garage-surface"
                      >
                        <UserMinus className="h-4 w-4" />
                      </button>
                    </li>
                  ))}
                </ul>
                {outside.length > 0 && (
                  <div className="flex gap-2">
                    <label htmlFor={`add-${circle.id}`} className="sr-only">
                      Add someone to {circle.name}
                    </label>
                    <select
                      id={`add-${circle.id}`}
                      value={adding[circle.id] ?? ''}
                      onChange={(e) => setAdding((prev) => ({ ...prev, [circle.id]: e.target.value }))}
                      className="min-h-11 flex-1 rounded-lg border border-garage-border bg-garage-surface px-3 text-garage-text"
                    >
                      <option value="">Add someone…</option>
                      {outside.map((p) => (
                        <option key={p.user_id} value={p.user_id}>
                          {p.name}
                        </option>
                      ))}
                    </select>
                    <Button variant="secondary" icon={Plus} onClick={() => void add(circle)} disabled={!adding[circle.id]}>
                      Add
                    </Button>
                  </div>
                )}
              </div>
            )
          })}

          <form
            className="flex gap-2"
            onSubmit={(e) => {
              e.preventDefault()
              void create()
            }}
          >
            <label htmlFor="new-circle" className="sr-only">
              New circle name
            </label>
            <input
              id="new-circle"
              value={newName}
              maxLength={60}
              placeholder="New circle, like Family"
              onChange={(e) => setNewName(e.target.value)}
              className="min-h-11 flex-1 rounded-lg border border-garage-border bg-garage-bg px-3 text-garage-text"
            />
            <Button type="submit" variant="primary" icon={Plus} disabled={!newName.trim()}>
              Make circle
            </Button>
          </form>
        </div>
      </Card>

      {settings && (
        <Card>
          <div className="space-y-4 p-6">
            <div>
              <h2 className="text-lg font-semibold text-garage-text">Alerts</h2>
              <p className="text-sm text-garage-text-muted">
                Sent through your notification services (Settings, Notifications), so everyone subscribed gets them.
              </p>
            </div>
            <label className="flex min-h-11 items-center gap-3">
              <input
                type="checkbox"
                checked={settings.notify_safety_alerts}
                onChange={(e) => void saveSettings({ ...settings, notify_safety_alerts: e.target.checked })}
                className="h-5 w-5 accent-(--accent-solid)"
              />
              <span className="text-sm text-garage-text">SOS, possible crashes and check-ins</span>
            </label>
            <label className="flex min-h-11 items-center gap-3">
              <input
                type="checkbox"
                checked={settings.notify_low_battery}
                onChange={(e) => void saveSettings({ ...settings, notify_low_battery: e.target.checked })}
                className="h-5 w-5 accent-(--accent-solid)"
              />
              <span className="text-sm text-garage-text">Someone's phone battery gets low (15%)</span>
            </label>
            <div className="flex flex-wrap items-center gap-3">
              <label htmlFor="speed-alert" className="text-sm text-garage-text">
                Speed alert
              </label>
              <select
                id="speed-alert"
                value={speedChoices.includes(speedShown) ? speedShown : speedChoices[0]}
                onChange={(e) => {
                  const shown = Number(e.target.value)
                  void saveSettings({ ...settings, speed_alert_kmh: metric ? shown : shown * KM_PER_MILE })
                }}
                className="min-h-11 rounded-lg border border-garage-border bg-garage-bg px-3 text-garage-text"
              >
                {speedChoices.map((v) => (
                  <option key={v} value={v}>
                    {v === 0 ? 'Off' : `Faster than ${v} ${metric ? 'km/h' : 'mph'}`}
                  </option>
                ))}
              </select>
            </div>
          </div>
        </Card>
      )}
    </div>
  )
}
