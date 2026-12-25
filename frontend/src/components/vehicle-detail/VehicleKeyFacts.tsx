import { useTranslation } from 'react-i18next'
import { Wrench, Fuel, DollarSign, Bell } from 'lucide-react'
import type { LucideIcon } from 'lucide-react'
import type { ReactNode } from 'react'
import type { VehicleDetailStats } from '../../types/vehicle'
import { useCurrencyPreference } from '../../hooks/useCurrencyPreference'
import { useDateLocale } from '../../hooks/useDateLocale'
import { formatCurrency } from '../../utils/formatUtils'
import { formatDateForDisplay } from '../../utils/dateUtils'
import { Mono } from '../ui'

interface VehicleKeyFactsProps {
  stats: VehicleDetailStats
}

/**
 * Vehicle Detail key-facts strip (P5 Task 5). Bespoke hairline grid (G4 (b)) —
 * four cells: Last Service / Last Fill-up / Spent {year} / Upcoming. The
 * odometer reading and overdue count live in the hero (Task 3), so this strip
 * renders the remaining four contract fields (each shown exactly once).
 */
export default function VehicleKeyFacts({ stats }: VehicleKeyFactsProps) {
  const { t } = useTranslation('vehicles')
  const { currencyCode, locale } = useCurrencyPreference()
  const dateLocale = useDateLocale()

  const fmtDate = (d: string | null | undefined): string =>
    d
      ? formatDateForDisplay(d, { year: 'numeric', month: 'short', day: 'numeric' }, dateLocale)
      : t('detail.notSpecified')

  // Each cell is a role="group" whose accessible name is its label (B9). The
  // value lives inside that group, so a test can bind value↔label with
  // `within(getByRole('group', { name: label }))` — swapping last_service_date
  // and last_fillup_date then fails, which a bare getByText could not catch.
  const cell = (icon: LucideIcon, ariaLabel: string, label: ReactNode, value: ReactNode) => {
    const Icon = icon
    return (
      <div role="group" aria-label={ariaLabel} className="rounded-[22px] bg-surface px-4 py-3.5 shadow-card">
        <div className="flex items-center justify-between gap-2">
          <div className="truncate text-sm font-semibold text-text-mute">{label}</div>
          <Icon aria-hidden="true" className="h-[18px] w-[18px] flex-none text-(--accent-fg)" />
        </div>
        <div className="mt-1.5 truncate text-[22px] font-extrabold text-text">{value}</div>
      </div>
    )
  }

  return (
    <div className="mt-5 grid grid-cols-2 gap-3 lg:grid-cols-4">
      {cell(
        Wrench,
        t('vehicleStats.lastService'),
        t('vehicleStats.lastService'),
        <Mono size="lg" weight="bold">{fmtDate(stats.last_service_date)}</Mono>,
      )}
      {cell(
        Fuel,
        t('vehicleStats.lastFillUp'),
        t('vehicleStats.lastFillUp'),
        <Mono size="lg" weight="bold">{fmtDate(stats.last_fillup_date)}</Mono>,
      )}
      {cell(
        DollarSign,
        t('detail.keyFacts.spent'),
        <>{t('detail.keyFacts.spent')} {stats.year}</>,
        <Mono size="lg" weight="bold">{formatCurrency(stats.spent_this_year, { currencyCode, locale, zeroIsValid: true })}</Mono>,
      )}
      {cell(Bell, t('detail.keyFacts.upcoming'), t('detail.keyFacts.upcoming'), <Mono size="lg" weight="bold">{stats.upcoming_count}</Mono>)}
    </div>
  )
}
