/**
 * Phone trackers for one vehicle (GarageTracker addition).
 *
 * A phone tracker lets the free Traccar Client app (iOS / Android), and later
 * the GarageTracker app, report a phone's location for this vehicle. The
 * owner creates one here and copies two values into the app: the Server URL
 * and the one-time Device identifier.
 */
import { useCallback, useEffect, useId, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { Copy, Loader2, Plus, Smartphone, Trash2 } from 'lucide-react'
import { Drawer, useConfirm } from '@/components/ui'
import {
  trackingService,
  type PhoneTracker,
  type PhoneTrackerCreateResponse,
} from '@/services/trackingService'
import { profileService, type Person } from '@/services/profileService'
import { useAuth } from '@/contexts/AuthContext'
import { useTimeFormat } from '@/hooks/useTimeFormat'
import { formatDateTime } from '@/utils/parseAPITimestamp'

interface Props {
  vin: string
  isOpen: boolean
  onClose: () => void
}

export default function PhoneTrackerModal({ vin, isOpen, onClose }: Props): ReactElement | null {
  const confirm = useConfirm()
  const { timeFormat } = useTimeFormat()
  const idBase = useId()
  const [loading, setLoading] = useState(true)
  const [trackers, setTrackers] = useState<PhoneTracker[]>([])
  const [serverUrl, setServerUrl] = useState('')
  const [label, setLabel] = useState('')
  const [creating, setCreating] = useState(false)
  const [revealed, setRevealed] = useState<PhoneTrackerCreateResponse | null>(null)
  const [removing, setRemoving] = useState<string | null>(null)
  const { user: me, authMode } = useAuth()
  const [people, setPeople] = useState<Person[]>([])
  const [driverId, setDriverId] = useState<number | null>(null)

  const load = useCallback(async (): Promise<void> => {
    setLoading(true)
    try {
      const data = await trackingService.listPhoneTrackers(vin)
      setTrackers(data.trackers)
      setServerUrl(data.server_url)
      if (authMode !== 'none') {
        const list = await profileService.listPeople().catch(() => [])
        setPeople(list)
      }
    } catch {
      toast.error('Could not load phone trackers')
    } finally {
      setLoading(false)
    }
  }, [vin, authMode])

  useEffect(() => {
    if (me?.id) setDriverId((current) => current ?? me.id)
  }, [me?.id])

  useEffect(() => {
    if (isOpen) void load()
    if (!isOpen) {
      setRevealed(null)
      setLabel('')
    }
  }, [isOpen, load])

  const copy = async (text: string, what: string): Promise<void> => {
    try {
      await navigator.clipboard.writeText(text)
      toast.success(`${what} copied`)
    } catch {
      toast.error('Could not copy. Select the text and copy it instead.')
    }
  }

  const create = async (): Promise<void> => {
    setCreating(true)
    try {
      const created = await trackingService.createPhoneTracker(vin, label.trim() || undefined, driverId)
      setRevealed(created)
      setLabel('')
      await load()
    } catch {
      toast.error('Could not create the phone tracker')
    } finally {
      setCreating(false)
    }
  }

  const changeDriver = async (tracker: PhoneTracker, value: string): Promise<void> => {
    const next = value === '' ? null : Number(value)
    try {
      await trackingService.setPhoneTrackerDriver(vin, tracker.device_id, next)
      setTrackers((prev) =>
        prev.map((t) =>
          t.device_id === tracker.device_id
            ? { ...t, driver_user_id: next, driver_name: people.find((p) => p.user_id === next)?.name ?? null }
            : t,
        ),
      )
    } catch {
      toast.error('Could not change who carries this phone')
    }
  }

  const changeMode = async (tracker: PhoneTracker, mode: 'always' | 'driving'): Promise<void> => {
    try {
      await trackingService.setPhoneTrackerDriver(vin, tracker.device_id, tracker.driver_user_id, mode)
      setTrackers((prev) => prev.map((t) => (t.device_id === tracker.device_id ? { ...t, vehicle_mode: mode } : t)))
    } catch {
      toast.error('Could not change when this phone counts for the vehicle')
    }
  }

  const remove = async (tracker: PhoneTracker): Promise<void> => {
    const ok = await confirm({
      message: `Remove "${tracker.label || tracker.device_id}"? That phone will stop updating this vehicle.`,
      confirmLabel: 'Remove',
    })
    if (!ok) return
    setRemoving(tracker.device_id)
    try {
      await trackingService.deletePhoneTracker(vin, tracker.device_id)
      setTrackers((prev) => prev.filter((t) => t.device_id !== tracker.device_id))
    } catch {
      toast.error('Could not remove the phone tracker')
    } finally {
      setRemoving(null)
    }
  }

  if (!isOpen) return null

  const field = (id: string, title: string, value: string): ReactElement => (
    <div>
      <label htmlFor={id} className="mb-1 block text-sm font-medium text-garage-text">
        {title}
      </label>
      <div className="flex gap-2">
        <input
          id={id}
          readOnly
          value={value}
          className="flex-1 rounded-lg border border-garage-border bg-garage-bg px-3 py-2 font-mono text-xs text-garage-text"
        />
        <button
          type="button"
          onClick={() => void copy(value, title)}
          aria-label={`Copy ${title}`}
          className="rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-garage-text hover:bg-garage-surface"
        >
          <Copy aria-hidden="true" className="h-4 w-4" />
        </button>
      </div>
    </div>
  )

  return (
    <Drawer
      open
      onClose={onClose}
      title="Phone trackers"
      icon={Smartphone}
      width="md"
      nested
      closeLabel="Close"
      footer={
        <button type="button" onClick={onClose} className="btn btn-secondary cursor-pointer rounded-lg">
          Done
        </button>
      }
    >
      <div className="space-y-6">
        <div className="rounded-lg border border-garage-border bg-garage-bg p-4 text-sm text-garage-text-muted">
          <p className="mb-2 font-medium text-garage-text">How to set up a phone</p>
          <ol className="list-decimal space-y-1 pl-5">
            <li>Install the free Traccar Client app (App Store or Google Play).</li>
            <li>Tap Add phone tracker below and copy the two values into the app.</li>
            <li>In the app, set location access to Always and turn tracking on.</li>
          </ol>
          <p className="mt-2">
            Your server must be reachable from the phone (for example through your Cloudflare tunnel).
          </p>
          <p className="mt-2">
            One phone can do double duty: set Carried by to its owner and choose "only while
            driving". The owner shows on the map all the time, and this vehicle only moves while
            they are driving it.
          </p>
        </div>

        {revealed && (
          <div className="space-y-3 rounded-lg border border-primary/30 bg-primary/5 p-4">
            {field(`${idBase}-url`, 'Server URL', revealed.server_url)}
            {field(`${idBase}-id`, 'Device identifier', revealed.identifier)}
            <p className="rounded-lg border border-yellow-500/30 bg-yellow-500/10 p-2 text-xs text-yellow-500">
              <strong>Copy the device identifier now.</strong> It is only shown once. If you lose it,
              remove this tracker and add a new one.
            </p>
            <button
              type="button"
              onClick={() => setRevealed(null)}
              className="w-full rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-sm text-garage-text hover:bg-garage-surface"
            >
              I've copied it
            </button>
          </div>
        )}

        {loading ? (
          <div className="flex justify-center py-8">
            <Loader2 className="h-6 w-6 animate-spin text-(--accent-fg)" />
          </div>
        ) : (
          <div className="space-y-2">
            {trackers.length === 0 ? (
              <p className="rounded-lg border border-dashed border-garage-border py-6 text-center text-garage-text-muted">
                No phone trackers yet.
              </p>
            ) : (
              trackers.map((t) => (
                <div
                  key={t.device_id}
                  className="flex items-center gap-3 rounded-lg border border-garage-border bg-garage-bg p-3"
                >
                  <Smartphone aria-hidden="true" className="h-5 w-5 text-garage-text-muted" />
                  <div className="min-w-0 flex-1">
                    <p className="truncate font-medium text-garage-text">{t.label || t.device_id}</p>
                    <p className="text-xs text-garage-text-muted">
                      {t.last_seen ? `Last update: ${formatDateTime(t.last_seen, timeFormat)}` : 'Waiting for its first update'}
                    </p>
                    {people.length > 0 && (
                      <select
                        aria-label={`Who carries ${t.label || t.device_id}`}
                        value={t.driver_user_id ?? ''}
                        onChange={(e) => void changeDriver(t, e.target.value)}
                        className="mt-1 rounded border border-garage-border bg-garage-bg px-2 py-1 text-xs text-garage-text"
                      >
                        <option value="">Nobody set</option>
                        {people.map((p) => (
                          <option key={p.user_id} value={p.user_id}>
                            Carried by {p.name}
                          </option>
                        ))}
                      </select>
                    )}
                    <select
                      aria-label={`When ${t.label || t.device_id} counts for this vehicle`}
                      value={t.vehicle_mode === 'driving' ? 'driving' : 'always'}
                      onChange={(e) => void changeMode(t, e.target.value === 'driving' ? 'driving' : 'always')}
                      className="mt-1 ml-1 rounded border border-garage-border bg-garage-bg px-2 py-1 text-xs text-garage-text"
                    >
                      <option value="always">Moves the vehicle: always</option>
                      <option value="driving">Moves the vehicle: only while driving</option>
                    </select>
                  </div>
                  <button
                    type="button"
                    onClick={() => void remove(t)}
                    disabled={removing === t.device_id}
                    aria-label={`Remove ${t.label || t.device_id}`}
                    className="rounded p-2 text-danger hover:bg-danger/20 disabled:opacity-50"
                  >
                    {removing === t.device_id ? (
                      <Loader2 className="h-4 w-4 animate-spin" />
                    ) : (
                      <Trash2 className="h-4 w-4" />
                    )}
                  </button>
                </div>
              ))
            )}
          </div>
        )}

        <div className="space-y-3 rounded-lg border border-garage-border p-4">
          <label htmlFor={`${idBase}-label`} className="block text-sm text-garage-text-muted">
            Name (optional), for example "My iPhone"
          </label>
          <input
            id={`${idBase}-label`}
            value={label}
            maxLength={100}
            onChange={(e) => setLabel(e.target.value)}
            className="w-full rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-garage-text focus:outline-none focus:ring-2 focus:ring-primary"
          />
          {people.length > 0 && (
            <>
              <label htmlFor={`${idBase}-driver`} className="block text-sm text-garage-text-muted">
                Whose phone is it?
              </label>
              <select
                id={`${idBase}-driver`}
                value={driverId ?? ''}
                onChange={(e) => setDriverId(e.target.value === '' ? null : Number(e.target.value))}
                className="w-full rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-garage-text"
              >
                <option value="">Nobody set</option>
                {people.map((p) => (
                  <option key={p.user_id} value={p.user_id}>
                    {p.name}
                  </option>
                ))}
              </select>
            </>
          )}
          <button
            type="button"
            onClick={() => void create()}
            disabled={creating}
            className="flex w-full items-center justify-center gap-2 rounded-lg bg-primary px-4 py-2 text-(--accent-on-solid) hover:bg-primary/90 disabled:opacity-50"
          >
            {creating ? <Loader2 className="h-4 w-4 animate-spin" /> : <Plus className="h-4 w-4" />}
            Add phone tracker
          </button>
          {serverUrl && !revealed && (
            <p className="text-xs text-garage-text-muted">
              Server URL for this server: <span className="font-mono">{serverUrl}</span>
            </p>
          )}
        </div>
      </div>
    </Drawer>
  )
}
