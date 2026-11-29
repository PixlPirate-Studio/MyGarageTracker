/**
 * "My phone" on the driver profile (GarageTracker): location sharing and the
 * personal phone trackers that put you, not a vehicle, on the live map.
 */
import { useCallback, useEffect, useId, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { Copy, Loader2, Plus, Smartphone, Trash2 } from 'lucide-react'
import { Button, Card, useConfirm } from '../ui'
import { profileService, type MyTracker, type MyTrackerCreated } from '../../services/profileService'
import { useTimeFormat } from '../../hooks/useTimeFormat'
import { formatDateTime } from '../../utils/parseAPITimestamp'

interface Props {
  sharing: boolean
  onSharingChange: (share: boolean) => void
}

export default function MyPhoneCard({ sharing, onSharingChange }: Props): ReactElement {
  const confirm = useConfirm()
  const { timeFormat } = useTimeFormat()
  const idBase = useId()
  const [trackers, setTrackers] = useState<MyTracker[]>([])
  const [loading, setLoading] = useState(true)
  const [creating, setCreating] = useState(false)
  const [savingShare, setSavingShare] = useState(false)
  const [revealed, setRevealed] = useState<MyTrackerCreated | null>(null)

  const load = useCallback(async (): Promise<void> => {
    try {
      setTrackers(await profileService.myTrackers())
    } catch {
      toast.error('Could not load your phones')
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => {
    void load()
  }, [load])

  const toggleSharing = async (): Promise<void> => {
    setSavingShare(true)
    try {
      const updated = await profileService.setSharing(!sharing)
      onSharingChange(updated.share_location)
    } catch {
      toast.error('Could not change location sharing')
    } finally {
      setSavingShare(false)
    }
  }

  const create = async (): Promise<void> => {
    setCreating(true)
    try {
      setRevealed(await profileService.createMyTracker('My phone'))
      await load()
    } catch {
      toast.error('Could not add your phone')
    } finally {
      setCreating(false)
    }
  }

  const remove = async (tracker: MyTracker): Promise<void> => {
    const ok = await confirm({
      message: `Remove "${tracker.label || 'this phone'}"? It will stop putting you on the map.`,
      confirmLabel: 'Remove',
    })
    if (!ok) return
    try {
      await profileService.deleteMyTracker(tracker.device_id)
      setTrackers((prev) => prev.filter((t) => t.device_id !== tracker.device_id))
    } catch {
      toast.error('Could not remove that phone')
    }
  }

  const copy = async (text: string, what: string): Promise<void> => {
    try {
      await navigator.clipboard.writeText(text)
      toast.success(`${what} copied`)
    } catch {
      toast.error('Could not copy. Select the text and copy it instead.')
    }
  }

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
          className="flex-1 rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-xs text-garage-text"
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
    <Card>
      <div className="space-y-5 p-6">
        <div>
          <h2 className="text-lg font-semibold text-garage-text">My phone</h2>
          <p className="text-sm text-garage-text-muted">
            Puts you on the live map wherever you are, like Life360, and tells everyone when you arrive at
            or leave a place.
          </p>
        </div>

        <label className="flex min-h-11 cursor-pointer items-center gap-3 rounded-lg border border-garage-border p-3">
          <input
            type="checkbox"
            checked={sharing}
            disabled={savingShare}
            onChange={() => void toggleSharing()}
            className="h-5 w-5 accent-(--accent-solid)"
          />
          <span className="flex-1">
            <span className="block text-sm font-medium text-garage-text">Share my location</span>
            <span className="block text-xs text-garage-text-muted">
              {sharing
                ? 'Others on this server can see where you are and your timeline.'
                : 'Hidden. Only you can see your location. Vehicles you drive still show.'}
            </span>
          </span>
        </label>

        {revealed && (
          <div className="space-y-3 rounded-lg border border-primary/30 bg-primary/5 p-4">
            {field(`${idBase}-url`, 'Server URL', revealed.server_url)}
            {field(`${idBase}-id`, 'Device identifier', revealed.identifier)}
            <p className="rounded-lg border border-yellow-500/30 bg-yellow-500/10 p-2 text-xs text-yellow-500">
              <strong>Copy the device identifier now.</strong> It is only shown once.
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
          <div className="flex justify-center py-4">
            <Loader2 className="h-5 w-5 animate-spin text-(--accent-fg)" />
          </div>
        ) : (
          trackers.length > 0 && (
            <ul className="space-y-2">
              {trackers.map((t) => (
                <li key={t.device_id} className="flex items-center gap-3 rounded-lg border border-garage-border bg-garage-bg p-3">
                  <Smartphone aria-hidden="true" className="h-5 w-5 text-garage-text-muted" />
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-medium text-garage-text">
                      {t.label || 'Phone'}
                      {t.vehicle_name ? ` · also moves ${t.vehicle_name}` : ''}
                    </p>
                    <p className="text-xs text-garage-text-muted">
                      {t.last_seen ? `Last update: ${formatDateTime(t.last_seen, timeFormat)}` : 'Waiting for its first update'}
                    </p>
                  </div>
                  {!t.vin && (
                    <button
                      type="button"
                      onClick={() => void remove(t)}
                      aria-label={`Remove ${t.label || 'phone'}`}
                      className="rounded p-2 text-danger hover:bg-danger/20"
                    >
                      <Trash2 className="h-4 w-4" />
                    </button>
                  )}
                </li>
              ))}
            </ul>
          )
        )}

        <div className="rounded-lg border border-garage-border bg-garage-bg p-4 text-sm text-garage-text-muted">
          <ol className="list-decimal space-y-1 pl-5">
            <li>Install the free Traccar Client app.</li>
            <li>Tap Add my phone and copy the two values into the app.</li>
            <li>Set location access to Always and turn tracking on.</li>
          </ol>
          <p className="mt-2">
            Already have this phone on a vehicle? Skip this. Instead open that vehicle's Phone trackers,
            set Carried by to you and choose "only while driving".
          </p>
        </div>

        <div className="flex justify-end">
          <Button variant="primary" icon={Plus} loading={creating} onClick={() => void create()}>
            Add my phone
          </Button>
        </div>
      </div>
    </Card>
  )
}
