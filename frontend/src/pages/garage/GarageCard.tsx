/**
 * A vehicle in the garage, like the app's card: a big photo (or a blue
 * gradient with the vehicle's icon), year/plate chips, the brand logo, what's
 * due next, the odometer, and quick buttons.
 */
import type { ReactElement } from 'react'
import { useNavigate } from 'react-router-dom'
import { Bike, Bus, Car, Check, Fuel, Sailboat, Tractor, Truck, Wrench, Share2 } from 'lucide-react'
import type { FleetNextDue, VehicleStatistics } from '../../types/dashboard'
import { useUnitFormatFor } from '../../hooks/useUnitFormat'
import { withBase } from '../../utils/basePath'
import BrandLogo from './BrandLogo'

type Status = 'overdue' | 'soon' | 'good' | 'none'

function vehicleIcon(type: VehicleStatistics['vehicle_type']) {
  switch (type) {
    case 'Truck': return Truck
    case 'RV': case 'FifthWheel': case 'TravelTrailer': case 'Trailer': return Bus
    case 'Motorcycle': case 'Bicycle': case 'EBike': return Bike
    case 'Boat': return Sailboat
    case 'Tractor': case 'Mower': return Tractor
    default: return Car
  }
}

export function statusOf(stats: VehicleStatistics): Status {
  if (stats.overdue_maintenance_count > 0) return 'overdue'
  if (stats.due_soon_maintenance_count > 0) return 'soon'
  if (stats.upcoming_maintenance_count > 0) return 'good'
  return 'none'
}

const TAG: Record<Exclude<Status, 'none'>, { text: string; cls: string }> = {
  overdue: { text: 'OVERDUE', cls: 'bg-danger text-white' },
  soon: { text: 'DUE SOON', cls: 'bg-(--accent-solid) text-(--accent-on-solid)' },
  good: { text: 'GOOD', cls: 'bg-white/90 text-[#1f4fb3]' },
}

function daysFrom(date: string): number {
  const d = new Date(`${date}T12:00:00`)
  const today = new Date()
  today.setHours(12, 0, 0, 0)
  return Math.round((d.getTime() - today.getTime()) / 86_400_000)
}

export function dueText(next: FleetNextDue, odometerKm: number | null, fmt: (km: number) => string): string {
  if (next.due_date) {
    const days = daysFrom(next.due_date)
    if (days < 0) return `Overdue by ${-days} day${days === -1 ? '' : 's'}`
    if (days === 0) return 'Due today'
    if (days < 45) return `In ${days} day${days === 1 ? '' : 's'}`
    const months = Math.round(days / 30.4)
    return `In about ${months} month${months === 1 ? '' : 's'}`
  }
  if (next.due_mileage_km) {
    const due = parseFloat(next.due_mileage_km)
    if (odometerKm != null) {
      const left = due - odometerKm
      return left <= 0 ? `Overdue by ${fmt(-left)}` : `In ${fmt(left)}`
    }
    return `At ${fmt(due)}`
  }
  return 'Coming up'
}

interface Props {
  stats: VehicleStatistics
  next: FleetNextDue | null
  selectMode?: boolean
  selected?: boolean
  onToggleSelect?: (vin: string) => void
}

export default function GarageCard({ stats, next, selectMode = false, selected = false, onToggleSelect }: Props): ReactElement {
  const navigate = useNavigate()
  const u = useUnitFormatFor()(stats.distance_unit)
  const status = statusOf(stats)
  const Icon = vehicleIcon(stats.vehicle_type)
  const title = stats.nickname || [stats.make, stats.model].filter(Boolean).join(' ') || stats.vin
  const subtitle = stats.nickname ? [stats.year, stats.make, stats.model].filter(Boolean).join(' ') : null
  const odometerKm = stats.latest_odometer_km ? parseFloat(stats.latest_odometer_km) : null
  const hours = stats.usage_unit === 'hours' && stats.latest_hours ? parseFloat(stats.latest_hours) : null
  const open = (tab?: string) => navigate(`/vehicles/${stats.vin}${tab ? `?tab=${tab}` : ''}`)
  const fmt = (km: number) => u.distance.formatPrimary(km)

  return (
    <article
      className={`relative overflow-hidden rounded-[26px] bg-surface shadow-card transition hover:-translate-y-0.5 hover:shadow-card-hover ${
        selected ? 'ring-4 ring-(--accent-solid)' : ''
      }`}
    >
      {status === 'overdue' ? <span aria-hidden className="absolute top-6 bottom-6 left-0 z-10 w-1 rounded-r bg-danger" /> : null}
      <button
        type="button"
        onClick={() => (selectMode ? onToggleSelect?.(stats.vin) : open())}
        className="ui-focus-ring relative block h-[190px] w-full cursor-pointer overflow-hidden text-left"
        aria-label={selectMode ? `Select ${title}` : `Open ${title}`}
      >
        {stats.main_photo_url ? (
          <img src={withBase(stats.main_photo_url)} alt="" className="absolute inset-0 h-full w-full object-cover" loading="lazy" />
        ) : (
          <div className="absolute inset-0 flex items-center justify-center bg-linear-to-br from-[#3f7be0] to-[#1f4fb3]">
            <Icon aria-hidden className="h-24 w-24 text-white/85" strokeWidth={1.4} />
          </div>
        )}
        <div className="absolute inset-0 bg-linear-to-b from-transparent via-transparent to-black/65" />
        <div className="absolute top-3 left-3 flex items-center gap-2">
          <BrandLogo make={stats.make} size={38} />
          {stats.is_shared_with_me ? (
            <span className="flex items-center gap-1 rounded-full bg-black/35 px-2.5 py-1 text-xs font-bold text-white backdrop-blur">
              <Share2 size={12} aria-hidden /> {stats.shared_by_username ?? 'Shared'}
            </span>
          ) : null}
        </div>
        <div className="absolute top-3 right-3 flex items-center gap-1.5">
          {selectMode ? (
            <span className={`flex h-7 w-7 items-center justify-center rounded-full border-2 border-white ${selected ? 'bg-(--accent-solid)' : 'bg-black/30'}`}>
              {selected ? <Check size={16} className="text-white" /> : null}
            </span>
          ) : status !== 'none' ? (
            <span className={`rounded-full px-2.5 py-1 text-[11px] font-extrabold tracking-[0.06em] ${TAG[status].cls}`}>{TAG[status].text}</span>
          ) : null}
        </div>
        <div className="absolute right-4 bottom-3.5 left-4">
          <div className="mb-1.5 flex gap-1.5">
            {stats.year ? <span className="rounded-full bg-white/20 px-2 py-0.5 text-xs font-bold text-white backdrop-blur">{stats.year}</span> : null}
            {stats.license_plate ? <span className="rounded-full bg-white/20 px-2 py-0.5 text-xs font-bold text-white uppercase backdrop-blur">{stats.license_plate}</span> : null}
          </div>
          <div className="truncate font-display text-[25px] leading-tight font-bold text-white">{title}</div>
          {subtitle ? <div className="truncate text-sm font-semibold text-white/85">{subtitle}</div> : null}
        </div>
      </button>

      <div className="space-y-3.5 p-4">
        <div className="flex items-start justify-between gap-3">
          <div className="min-w-0">
            <div className="text-xs font-extrabold tracking-[0.08em] text-text-mute uppercase">{next ? next.label : 'Next up'}</div>
            {next ? (
              <div className={`mt-0.5 text-[17px] font-bold ${status === 'overdue' ? 'text-danger' : status === 'soon' ? 'text-(--accent-fg)' : 'text-text'}`}>
                {dueText(next, odometerKm, fmt)}
              </div>
            ) : (
              <div className="mt-0.5 text-[15px] font-semibold text-text-mute">Log a service to start reminders</div>
            )}
          </div>
          {odometerKm != null || hours != null ? (
            <div className="flex-none text-right">
              <div className="text-xs font-extrabold tracking-[0.08em] text-text-mute uppercase">{hours != null ? 'Hours' : 'Odometer'}</div>
              <div className="mt-0.5 text-xl font-extrabold tabular-nums">
                {hours != null ? Math.round(hours).toLocaleString() : fmt(odometerKm ?? 0)}
              </div>
            </div>
          ) : null}
        </div>
        <div className="flex gap-2">
          <button
            type="button"
            onClick={() => open('service')}
            className={`ui-focus-ring flex flex-1 items-center justify-center gap-2 rounded-full px-4 py-2.5 text-sm font-bold transition ${
              status === 'overdue' ? 'bg-danger text-white hover:brightness-110' : 'bg-surface-2 text-text hover:bg-surface-3'
            }`}
          >
            <Wrench size={16} aria-hidden /> {status === 'overdue' && next ? `Log ${next.label.toLowerCase()}` : 'Log service'}
          </button>
          <button
            type="button"
            onClick={() => open('fuel')}
            className="ui-focus-ring flex items-center justify-center gap-2 rounded-full bg-(--accent-solid) px-5 py-2.5 text-sm font-bold text-(--accent-on-solid) hover:brightness-110"
          >
            <Fuel size={16} aria-hidden /> Fill up
          </button>
        </div>
      </div>
    </article>
  )
}
