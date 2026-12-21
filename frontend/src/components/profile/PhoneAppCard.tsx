/**
 * "Phone app" on the driver profile (GarageTracker): a QR code that signs the
 * GarageTracker iPhone app in to this server, and the phones signed in now.
 */
import { useCallback, useEffect, useMemo, useState, type ReactElement } from 'react'
import { toast } from 'sonner'
import { encode } from 'uqr'
import { Loader2, QrCode, Smartphone } from 'lucide-react'
import { Button, Card, useConfirm } from '../ui'
import { appDevicesService, pairLink, type AppDevice, type PairCode } from '../../services/appDevicesService'
import { useTimeFormat } from '../../hooks/useTimeFormat'
import { formatDateTime } from '../../utils/parseAPITimestamp'
import { withBase } from '../../utils/basePath'

/** This server's address as the phone should use it. */
function serverAddress(): string {
  return `${window.location.origin}${withBase('/')}`.replace(/\/+$/, '')
}

function QrImage({ text }: { text: string }): ReactElement {
  const path = useMemo(() => {
    const qr = encode(text, { border: 2 })
    let d = ''
    qr.data.forEach((row, y) =>
      row.forEach((dark, x) => {
        if (dark) d += `M${x} ${y}h1v1h-1z`
      }),
    )
    return { d, size: qr.size }
  }, [text])
  return (
    <svg
      role="img"
      aria-label="QR code for the GarageTracker app"
      viewBox={`0 0 ${path.size} ${path.size}`}
      shapeRendering="crispEdges"
      className="h-56 w-56 rounded-lg"
    >
      <rect width={path.size} height={path.size} fill="#ffffff" />
      <path d={path.d} fill="#000000" />
    </svg>
  )
}

export default function PhoneAppCard(): ReactElement {
  const confirm = useConfirm()
  const { timeFormat } = useTimeFormat()
  const [devices, setDevices] = useState<AppDevice[]>([])
  const [loading, setLoading] = useState(true)
  const [making, setMaking] = useState(false)
  const [code, setCode] = useState<(PairCode & { until: number }) | null>(null)
  const [now, setNow] = useState(() => Date.now())
  const server = serverAddress()

  const load = useCallback(async (): Promise<void> => {
    try {
      setDevices(await appDevicesService.list())
    } catch {
      // Sign-in off, or an older server: the list just stays empty.
    } finally {
      setLoading(false)
    }
  }, [])

  useEffect(() => {
    void load()
  }, [load])

  // Count the code down, and notice the phone signing in.
  useEffect(() => {
    if (!code) return
    const tick = window.setInterval(() => setNow(Date.now()), 1000)
    const poll = window.setInterval(() => void load(), 5000)
    return () => {
      window.clearInterval(tick)
      window.clearInterval(poll)
    }
  }, [code, load])

  const left = code ? Math.max(0, Math.round((code.until - now) / 1000)) : 0
  useEffect(() => {
    if (code && left === 0) setCode(null)
  }, [code, left])

  const make = async (): Promise<void> => {
    setMaking(true)
    try {
      const made = await appDevicesService.makeCode()
      setCode({ ...made, until: Date.now() + made.expires_in * 1000 })
      setNow(Date.now())
    } catch {
      toast.error('Could not make a code. Is sign-in turned on?')
    } finally {
      setMaking(false)
    }
  }

  const signOut = async (device: AppDevice): Promise<void> => {
    const ok = await confirm({
      message: `Sign out "${device.name}"? It will need to sign in again.`,
      confirmLabel: 'Sign out',
    })
    if (!ok) return
    try {
      await appDevicesService.signOut(device.id)
      setDevices((prev) => prev.filter((d) => d.id !== device.id))
    } catch {
      toast.error('Could not sign that phone out')
    }
  }

  return (
    <Card>
      <div className="space-y-5 p-6">
        <div>
          <h2 className="text-lg font-semibold text-garage-text">Phone app</h2>
          <p className="text-sm text-garage-text-muted">
            Sign the GarageTracker app in to this server by scanning a code, instead of typing the address and your
            password.
          </p>
        </div>

        {code ? (
          <div className="flex flex-col items-center gap-3 rounded-lg border border-garage-border bg-garage-bg p-4 text-center">
            <QrImage text={pairLink(server, code.code)} />
            <p className="text-sm text-garage-text">
              In the app tap <strong>Scan code</strong>, or point the iPhone camera here.
            </p>
            <p className="text-xs text-garage-text-muted">
              Typing instead? Server <span className="font-medium text-garage-text">{server}</span>, code{' '}
              <span className="font-semibold tracking-widest text-garage-text">{code.code}</span>
            </p>
            <p className="text-xs text-garage-text-muted">
              Works once, for {Math.floor(left / 60)}:{String(left % 60).padStart(2, '0')} more.
            </p>
            <Button variant="secondary" onClick={() => setCode(null)}>
              Done
            </Button>
          </div>
        ) : (
          <div className="flex justify-end">
            <Button variant="primary" icon={QrCode} loading={making} onClick={() => void make()}>
              Connect the app
            </Button>
          </div>
        )}

        {loading ? (
          <div className="flex justify-center py-2">
            <Loader2 className="h-5 w-5 animate-spin text-(--accent-fg)" />
          </div>
        ) : (
          devices.length > 0 && (
            <ul className="space-y-2">
              {devices.map((d) => (
                <li key={d.id} className="flex items-center gap-3 rounded-lg border border-garage-border bg-garage-bg p-3">
                  <Smartphone aria-hidden="true" className="h-5 w-5 text-garage-text-muted" />
                  <div className="min-w-0 flex-1">
                    <p className="truncate text-sm font-medium text-garage-text">{d.name}</p>
                    <p className="text-xs text-garage-text-muted">
                      {d.last_used_at ? `Last used ${formatDateTime(d.last_used_at, timeFormat)}` : 'Signed in'}
                    </p>
                  </div>
                  <button
                    type="button"
                    onClick={() => void signOut(d)}
                    className="rounded px-2 py-1 text-xs text-danger hover:bg-danger/20"
                  >
                    Sign out
                  </button>
                </li>
              ))}
            </ul>
          )
        )}
      </div>
    </Card>
  )
}
