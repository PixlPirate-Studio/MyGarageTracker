/**
 * Share Location (My Garage Tracker addition).
 *
 * Sends this browser's GPS position for a chosen vehicle, so the live map can
 * be tested without the phone app. Browsers only share location while this
 * page is open and the screen is on, and only over https (or localhost). For
 * real background tracking use a phone tracker with Traccar Client.
 */
import { useEffect, useRef, useState, type ReactElement } from 'react'
import { Link } from 'react-router-dom'
import { MapPin, Navigation, Square } from 'lucide-react'
import { PageHeader, Card, Button } from '../components/ui'
import { vehicleService } from '../services/vehicleService'
import { trackingService } from '../services/trackingService'

interface VehicleOption {
  vin: string
  label: string
}

/** Don't post more often than this, however often the browser reports. */
const MIN_INTERVAL_MS = 5_000

export default function TrackTest(): ReactElement {
  const [vehicles, setVehicles] = useState<VehicleOption[]>([])
  const [vin, setVin] = useState('')
  const [sharing, setSharing] = useState(false)
  const [status, setStatus] = useState('Not sharing')
  const [sent, setSent] = useState(0)
  const [last, setLast] = useState<{ lat: number; lon: number; accuracy: number } | null>(null)
  const watchId = useRef<number | null>(null)
  const lastSent = useRef(0)

  useEffect(() => {
    vehicleService
      .list()
      .then((data) => {
        const options = data.vehicles.map((v) => ({
          vin: v.vin,
          label: v.nickname || [v.year, v.make, v.model].filter(Boolean).join(' ') || v.vin,
        }))
        setVehicles(options)
        if (options.length > 0) setVin((current) => current || options[0].vin)
      })
      .catch(() => setStatus('Could not load your vehicles'))
  }, [])

  const stop = (): void => {
    if (watchId.current !== null) navigator.geolocation.clearWatch(watchId.current)
    watchId.current = null
    setSharing(false)
    setStatus('Stopped')
  }

  useEffect(() => () => {
    if (watchId.current !== null) navigator.geolocation.clearWatch(watchId.current)
  }, [])

  const start = (): void => {
    if (!('geolocation' in navigator)) {
      setStatus('This browser has no location support')
      return
    }
    if (!window.isSecureContext) {
      setStatus('Location only works over https. Open this page through your https address.')
      return
    }
    setSharing(true)
    setStatus('Waiting for a GPS fix...')
    lastSent.current = 0
    watchId.current = navigator.geolocation.watchPosition(
      (pos) => {
        const { latitude, longitude, accuracy, speed, heading, altitude } = pos.coords
        setLast({ lat: latitude, lon: longitude, accuracy })
        const now = Date.now()
        if (now - lastSent.current < MIN_INTERVAL_MS) return
        lastSent.current = now
        trackingService
          .sendBrowserPing({
            vin,
            latitude,
            longitude,
            speed_ms: speed !== null && speed >= 0 ? speed : null,
            heading: heading !== null && !Number.isNaN(heading) ? heading : null,
            altitude,
          })
          .then(() => {
            setSent((n) => n + 1)
            setStatus('Sharing. Keep this page open with the screen on.')
          })
          .catch(() => setStatus('Could not send the position. Retrying with the next fix.'))
      },
      (err) => {
        setStatus(
          err.code === err.PERMISSION_DENIED
            ? 'Location permission was denied. Allow it in your browser settings and try again.'
            : `Location error: ${err.message}`,
        )
        if (err.code === err.PERMISSION_DENIED) stop()
      },
      { enableHighAccuracy: true, maximumAge: 5_000, timeout: 30_000 },
    )
  }

  return (
    <div className="container mx-auto px-4 py-8">
      <PageHeader title="Share Location" />
      <div className="mx-auto max-w-xl space-y-6">
        <Card>
          <div className="space-y-4 p-6">
            <p className="text-sm text-garage-text-muted">
              Test the live map by sharing this device's location for one of your vehicles. It only
              works while this page stays open. For tracking in the background, set up a phone
              tracker (open a vehicle, choose Edit, then Phone trackers).
            </p>
            <div>
              <label htmlFor="track-vehicle" className="mb-1 block text-sm font-medium text-garage-text">
                Vehicle
              </label>
              <select
                id="track-vehicle"
                value={vin}
                disabled={sharing}
                onChange={(e) => setVin(e.target.value)}
                className="w-full rounded-lg border border-garage-border bg-garage-bg px-3 py-2 text-garage-text"
              >
                {vehicles.map((v) => (
                  <option key={v.vin} value={v.vin}>
                    {v.label}
                  </option>
                ))}
              </select>
            </div>
            {sharing ? (
              <Button variant="secondary" icon={Square} onClick={stop}>
                Stop sharing
              </Button>
            ) : (
              <Button variant="primary" icon={Navigation} onClick={start} disabled={!vin}>
                Start sharing
              </Button>
            )}
            <div className="rounded-lg border border-garage-border bg-garage-bg p-3 text-sm" aria-live="polite">
              <p className="text-garage-text">{status}</p>
              {last && (
                <p className="mt-1 flex items-center gap-1 font-mono text-xs text-garage-text-muted">
                  <MapPin aria-hidden="true" className="h-3 w-3" />
                  {last.lat.toFixed(5)}, {last.lon.toFixed(5)} (±{Math.round(last.accuracy)} m) · {sent} sent
                </p>
              )}
            </div>
            <Link to="/" className="text-sm text-(--accent-fg)">
              Back to the dashboard map
            </Link>
          </div>
        </Card>
      </div>
    </div>
  )
}
