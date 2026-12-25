/**
 * Hook GarageTracker up to Home Assistant / Homebridge: make a key for a wall
 * tablet, copy the wall-display link, and (admins) set a webhook for SOS.
 */
import { useEffect, useState, type ReactElement } from 'react'
import { Check, Copy, House, KeyRound, Monitor, Webhook } from 'lucide-react'
import api from '../../services/api'
import { useAuth } from '../../contexts/AuthContext'

function CopyRow({ label, value }: { label: string; value: string }): ReactElement {
  const [done, setDone] = useState(false)
  return (
    <div>
      <div className="mb-1 text-xs font-semibold uppercase tracking-wide text-text-mute">{label}</div>
      <div className="flex items-center gap-2 rounded-row bg-surface-2 px-3 py-2">
        <code className="min-w-0 flex-1 truncate text-sm">{value}</code>
        <button
          type="button"
          aria-label={`Copy ${label}`}
          className="flex-none rounded-chip p-1.5 text-(--accent-fg) hover:bg-surface-3"
          onClick={() => { void navigator.clipboard?.writeText(value); setDone(true); window.setTimeout(() => setDone(false), 1500) }}
        >
          {done ? <Check size={16} /> : <Copy size={16} />}
        </button>
      </div>
    </div>
  )
}

export default function HomeAssistantCard(): ReactElement {
  const { isAdmin } = useAuth()
  const [key, setKey] = useState<string | null>(null)
  const [making, setMaking] = useState(false)
  const [error, setError] = useState<string | null>(null)
  const [hook, setHook] = useState('')
  const [saved, setSaved] = useState(false)

  useEffect(() => {
    api.get<{ webhook_url: string }>('/home/settings').then((r) => setHook(r.data.webhook_url)).catch(() => undefined)
  }, [])

  const origin = window.location.origin + (import.meta.env.BASE_URL ?? '/').replace(/\/$/, '')

  async function makeKey() {
    setMaking(true); setError(null)
    try {
      const r = await api.post<{ secret: string }>('/auth/me/widget-keys', { name: 'Home Assistant / wall tablet' })
      setKey(r.data.secret)
    } catch {
      setError('Couldn’t make a key. Keys need sign-in turned on for this server.')
    } finally {
      setMaking(false)
    }
  }

  async function saveHook() {
    setError(null)
    try {
      await api.put('/home/settings', { webhook_url: hook.trim() })
      setSaved(true); window.setTimeout(() => setSaved(false), 1800)
    } catch {
      setError('That webhook didn’t save. It needs to start with http:// or https://')
    }
  }

  return (
    <div className="space-y-4 rounded-card border border-border bg-surface p-5">
      <div className="flex items-center gap-3">
        <span className="flex h-11 w-11 items-center justify-center rounded-icon bg-primary/12 text-(--accent-fg)"><House size={20} aria-hidden /></span>
        <div>
          <div className="font-bold">Home Assistant & Homebridge</div>
          <div className="text-sm text-text-mute">Show SOS alerts and the family map on a wall tablet</div>
        </div>
      </div>

      {key ? (
        <div className="space-y-3">
          <p className="text-sm font-semibold text-danger">Copy these now. The key won’t be shown again.</p>
          <CopyRow label="Wall display link" value={`${origin}/wall#key=${key}`} />
          <CopyRow label="Key (X-API-Key)" value={key} />
          <CopyRow label="SOS address (for sensors)" value={`${origin}/api/home/sos`} />
          <CopyRow label="Family address (map info)" value={`${origin}/api/home/family`} />
        </div>
      ) : (
        <button
          type="button"
          onClick={() => void makeKey()}
          disabled={making}
          className="flex w-full items-center justify-center gap-2 rounded-control bg-(--accent-solid) px-4 py-3 font-semibold text-(--accent-on-solid) disabled:opacity-60"
        >
          <KeyRound size={18} aria-hidden /> {making ? 'Making…' : 'Make a key for my wall tablet'}
        </button>
      )}

      <p className="flex gap-2 text-sm text-text-mute">
        <Monitor size={16} className="mt-0.5 flex-none" aria-hidden />
        The key can only see the map and SOS alerts, nothing else. You can turn it off any time in Settings › Integrations.
      </p>

      {isAdmin ? (
        <div className="space-y-2 border-t border-border pt-4">
          <label htmlFor="ha-hook" className="flex items-center gap-2 text-sm font-semibold"><Webhook size={16} aria-hidden /> Home Assistant webhook (optional)</label>
          <p className="text-sm text-text-mute">Paste a webhook address and SOS, crash and “I’m safe” are sent to it the moment they happen.</p>
          <div className="flex gap-2">
            <input
              id="ha-hook"
              value={hook}
              onChange={(e) => setHook(e.target.value)}
              placeholder="http://homeassistant.local:8123/api/webhook/garagetracker_sos"
              className="min-w-0 flex-1 rounded-control border border-border bg-surface-2 px-3 py-2 text-sm"
            />
            <button type="button" onClick={() => void saveHook()} className="rounded-control bg-(--accent-solid) px-4 py-2 text-sm font-semibold text-(--accent-on-solid)">
              {saved ? 'Saved' : 'Save'}
            </button>
          </div>
        </div>
      ) : null}
      {error ? <p className="text-sm font-semibold text-danger">{error}</p> : null}
    </div>
  )
}
