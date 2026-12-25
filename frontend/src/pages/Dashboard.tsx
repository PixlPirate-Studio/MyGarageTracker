import { useState, useEffect, useMemo, useCallback, useRef } from 'react'
import { Link, useLocation } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { useQueryClient } from '@tanstack/react-query'
import { Plus, Car as CarIcon, RefreshCw, ChevronDown, ChevronRight, AlertCircle, AlertTriangle, Users, Archive, CheckSquare, Bell, BarChart3, CheckCircle2, CalendarClock, Package, Wrench, Shield, BookUser } from 'lucide-react'
import GarageCard from './garage/GarageCard'
import { useCurrencyPreference } from '../hooks/useCurrencyPreference'
import { formatDateForDisplay } from '../utils/dateUtils'
import { VehicleUnitScope } from '../contexts/VehicleUnitScope'
import ExternalVehicleCard from '../components/ExternalVehicleCard'
import ExternalVehicleModal from '../components/modals/ExternalVehicleModal'
import BulkArchiveModal from '../components/modals/BulkArchiveModal'
import VehicleWizard from '../components/VehicleWizard'

import { Dropdown, Button, EmptyState, Card } from '../components/ui'
import type { DropdownItem } from '../components/ui'
import type { DashboardResponse, VehicleStatistics } from '../types/dashboard'
import type { ExternalVehicle } from '../types/externalVehicle'
import { listExternalVehicles } from '../services/externalVehicleService'
import api from '../services/api'
import { isSettingOn } from '../utils/settingSwitch'
import type { PublicSetting } from '../utils/publicUnitDefaults'
import { publicSettingsQuery } from '../hooks/queries/usePublicSettings'
import { useDashboardSortOrder } from '../hooks/useDashboardSort'
import { DASHBOARD_SORT_OPTIONS, type DashboardSort } from '../constants/dashboardSort'

// One class for all three card grids. min() lets a card shrink below 340 on a
// phone narrower than 372, or the page scrolls sideways.
const CARD_GRID = 'grid grid-cols-[repeat(auto-fill,minmax(min(360px,100%),1fr))] gap-6'

function sortVehicles(vehicles: VehicleStatistics[], sortBy: DashboardSort): VehicleStatistics[] {
  return [...vehicles].sort((a, b) => {
    switch (sortBy) {
      case 'name':
        return `${a.year} ${a.make} ${a.model}`.localeCompare(`${b.year} ${b.make} ${b.model}`)
      case 'year-new':
        return (b.year ?? 0) - (a.year ?? 0)
      case 'year-old':
        return (a.year ?? 0) - (b.year ?? 0)
      case 'maintenance':
        if (b.overdue_maintenance_count !== a.overdue_maintenance_count) {
          return b.overdue_maintenance_count - a.overdue_maintenance_count
        }
        return b.upcoming_maintenance_count - a.upcoming_maintenance_count
      default:
        return 0
    }
  })
}

function settingEnabled(settings: PublicSetting[], key: string): boolean {
  const row = settings.find((s) => s.key === key)
  return isSettingOn(row?.value)
}

export default function Dashboard() {
  const { t } = useTranslation('vehicles')
  const location = useLocation()
  const [dashboard, setDashboard] = useState<DashboardResponse | null>(null)
  const [externalVehicles, setExternalVehicles] = useState<ExternalVehicle[]>([])
  const [familyFriendsEnabled, setFamilyFriendsEnabled] = useState(false)
  const [loading, setLoading] = useState(true)
  const [error, setError] = useState<string | null>(null)
  const [showWizard, setShowWizard] = useState(false)
  const { sortBy, choose: chooseSort } = useDashboardSortOrder()
  const [showExternalModal, setShowExternalModal] = useState(false)
  const [editingExternal, setEditingExternal] = useState<ExternalVehicle | null>(null)
  const [selectMode, setSelectMode] = useState(false)
  const [selectedVins, setSelectedVins] = useState<Set<string>>(new Set())
  const [showBulkArchive, setShowBulkArchive] = useState(false)

  const queryClient = useQueryClient()
  const { formatCurrency } = useCurrencyPreference()

  const tRef = useRef(t)
  useEffect(() => {
    tRef.current = t
  }, [t])

  const loadDashboard = useCallback(async () => {
    setError(null)
    try {
      // The shared public settings: cached, so a revisit doesn't ask again,
      // and a Settings save refreshes it.
      const [dashRes, settings] = await Promise.all([
        api.get('/dashboard'),
        queryClient.fetchQuery(publicSettingsQuery).catch((): PublicSetting[] => []),
      ])
      const ffEnabled = settingEnabled(settings, 'family_friends_enabled')
      setFamilyFriendsEnabled(ffEnabled)

      let extVehicles: ExternalVehicle[] = []
      if (ffEnabled) {
        const extRes = await listExternalVehicles().catch(() => ({
          vehicles: [] as ExternalVehicle[],
          total: 0,
        }))
        extVehicles = extRes.vehicles
      }

      setDashboard(dashRes.data)
      setExternalVehicles(extVehicles)
    } catch {
      setError(tRef.current('dashboard.loadError'))
    } finally {
      setLoading(false)
    }
  }, [queryClient])

  useEffect(() => {
    loadDashboard()
  }, [location.key, loadDashboard])

  const handleVehicleCreated = () => {
    loadDashboard()
  }

  const vehicles = dashboard?.vehicles
  const ownedVehicles = useMemo(() => {
    if (!vehicles) return []
    return sortVehicles(
      vehicles.filter((v) => !v.is_shared_with_me),
      sortBy,
    )
  }, [vehicles, sortBy])

  const sharedVehicles = useMemo(() => {
    if (!vehicles) return []
    return sortVehicles(
      vehicles.filter((v) => v.is_shared_with_me),
      sortBy,
    )
  }, [vehicles, sortBy])

  const referenceVehicles = useMemo(
    () => (familyFriendsEnabled ? externalVehicles : []),
    [externalVehicles, familyFriendsEnabled],
  )

  const showFamilyEmpty =
    familyFriendsEnabled &&
    referenceVehicles.length === 0 &&
    (ownedVehicles.length > 0 || sharedVehicles.length > 0)
  const showFamilySection = familyFriendsEnabled && (referenceVehicles.length > 0 || showFamilyEmpty)
  const showSharedSection = sharedVehicles.length > 0

  const ownedCount = ownedVehicles.length
  const hasAnyContent =
    ownedCount > 0 || sharedVehicles.length > 0 || referenceVehicles.length > 0

  const sortItems: DropdownItem[] = DASHBOARD_SORT_OPTIONS.map((option) => ({
    id: option.value,
    label: t(option.labelKey),
    checked: sortBy === option.value,
    onSelect: () => chooseSort(option.value),
  }))
  const sortLabel = sortItems.find((i) => i.checked)?.label ?? ''

  const openExternalModal = (vehicle?: ExternalVehicle) => {
    setEditingExternal(vehicle ?? null)
    setShowExternalModal(true)
  }

  const closeExternalModal = () => {
    setShowExternalModal(false)
    setEditingExternal(null)
  }

  const showSort = ownedCount > 0 || sharedVehicles.length > 0

  const toggleSelectMode = () => {
    setSelectMode((prev) => {
      if (prev) setSelectedVins(new Set())
      return !prev
    })
  }

  const toggleVin = (vin: string) => {
    setSelectedVins((prev) => {
      const next = new Set(prev)
      if (next.has(vin)) next.delete(vin)
      else next.add(vin)
      return next
    })
  }

  const fleet = dashboard?.fleet_health
  const nextByVin = new Map((fleet?.next_due_by_vehicle ?? []).map((n) => [n.vin, n]))
  const spent = fleet ? parseFloat(fleet.spent_this_year) : 0
  const monthsSoFar = Math.max(1, (Date.now() - new Date(new Date().getFullYear(), 0, 1).getTime()) / (30.44 * 86_400_000))

  return (
    <>
      <div className="mx-auto max-w-[1400px] px-[clamp(16px,3vw,36px)] py-7">
        <div className="mb-6 flex flex-wrap items-center gap-3">
          <h1 className="mr-auto font-display text-[clamp(32px,3.6vw,44px)] font-bold">{t('dashboard.title')}</h1>
          {showSort && (
            <Dropdown
              label={t('dashboard.sortVehicles')}
              align="left"
              items={sortItems}
              trigger={
                <>
                  {t('dashboard.sortTrigger', { label: sortLabel })}
                  <ChevronDown aria-hidden="true" className="h-4 w-4" />
                </>
              }
            />
          )}
          {ownedCount > 1 && (
            <Button variant="secondary" icon={selectMode ? CheckSquare : Archive} onClick={toggleSelectMode}>
              {selectMode ? t('dashboard.cancelSelect') : t('dashboard.selectVehicles')}
            </Button>
          )}
          {selectMode && selectedVins.size > 0 && (
            <Button variant="primary" icon={Archive} onClick={() => setShowBulkArchive(true)}>
              {t('dashboard.bulkArchive')} ({selectedVins.size})
            </Button>
          )}
          <Link
            to="/calendar"
            aria-label={fleet && fleet.overdue_count > 0 ? `Reminders, ${fleet.overdue_count} overdue` : 'Reminders'}
            className="ui-focus-ring relative flex h-11 w-11 items-center justify-center rounded-full bg-surface shadow-card hover:bg-surface-2"
          >
            <Bell size={18} aria-hidden />
            {fleet && fleet.overdue_count > 0 ? (
              <span className="absolute -top-1 -right-1 flex h-5 min-w-5 items-center justify-center rounded-full bg-danger px-1 text-[11px] font-extrabold text-white">
                {fleet.overdue_count}
              </span>
            ) : null}
          </Link>
          <button
            type="button"
            onClick={() => setShowWizard(true)}
            aria-label={t('dashboard.addVehicle')}
            title={t('dashboard.addVehicle')}
            className="ui-focus-ring flex h-11 items-center gap-2 rounded-full bg-(--accent-solid) px-4 font-bold text-(--accent-on-solid) shadow-accent hover:brightness-110"
          >
            <Plus size={18} aria-hidden /> <span className="max-sm:hidden">{t('dashboard.addVehicle')}</span>
          </button>
        </div>

        {loading ? (
          <div className="flex items-center justify-center py-16" role="status" aria-label={t('dashboard.loading')}>
            <div className="h-8 w-8 animate-spin rounded-full border-4 border-[color:var(--accent-solid)] border-t-transparent" />
            <span className="sr-only">{t('dashboard.loading')}</span>
          </div>
        ) : error ? (
          <Card padding="none">
            <EmptyState
              icon={AlertCircle}
              title={error}
              action={
                <Button variant="secondary" icon={RefreshCw} onClick={loadDashboard}>
                  {t('common:retry')}
                </Button>
              }
            />
          </Card>
        ) : dashboard && hasAnyContent ? (
          <div className="space-y-9">
            {fleet && ownedVehicles.length + sharedVehicles.length > 0 ? (
              <div className="grid gap-4 sm:grid-cols-2 xl:grid-cols-4">
                <Link to="/analytics" className="ui-focus-ring flex items-center gap-4 rounded-card bg-surface p-5 shadow-card hover:bg-surface-2 sm:col-span-2 xl:col-span-1">
                  <div className="min-w-0 flex-1">
                    <div className="text-xs font-extrabold tracking-[0.08em] text-text-mute uppercase">Spent in {fleet.year}</div>
                    <div className="mt-1 text-3xl font-extrabold tabular-nums">{formatCurrency(fleet.spent_this_year, { zeroIsValid: true })}</div>
                    <div className="text-sm text-text-mute">
                      {spent > 0 ? `About ${formatCurrency(String(spent / monthsSoFar), { zeroIsValid: true })} a month` : 'Fill-ups and services add up here'}
                    </div>
                  </div>
                  <BarChart3 className="text-(--accent-fg)" aria-hidden />
                  <ChevronRight className="text-text-faint" aria-hidden />
                </Link>
                <Link to="/calendar" className="ui-focus-ring flex items-center gap-4 rounded-card bg-surface p-5 shadow-card hover:bg-surface-2 max-sm:hidden">
                  <span className={`flex h-12 w-12 flex-none items-center justify-center rounded-icon ${fleet.overdue_count > 0 ? 'bg-danger/15 text-danger' : 'bg-(--accent-soft) text-(--accent-fg)'}`}>
                    {fleet.overdue_count > 0 ? <AlertTriangle aria-hidden /> : <CheckCircle2 aria-hidden />}
                  </span>
                  <div>
                    <div className={`text-2xl font-extrabold ${fleet.overdue_count > 0 ? 'text-danger' : ''}`}>
                      {fleet.overdue_count > 0 ? `${fleet.overdue_count} overdue` : 'All caught up'}
                    </div>
                    <div className="text-sm text-text-mute">{fleet.upcoming_30d_count} due in the next 30 days</div>
                  </div>
                </Link>
                <div className="flex items-center gap-4 rounded-card bg-surface p-5 shadow-card max-sm:hidden">
                  <span className="flex h-12 w-12 flex-none items-center justify-center rounded-icon bg-(--accent-soft) text-(--accent-fg)"><CalendarClock aria-hidden /></span>
                  <div className="min-w-0">
                    <div className="text-xs font-extrabold tracking-[0.08em] text-text-mute uppercase">Next up</div>
                    <div className="truncate text-lg font-bold">{fleet.next_due ? fleet.next_due.label : 'Nothing scheduled'}</div>
                    {fleet.next_due ? (
                      <div className="truncate text-sm text-text-mute">
                        {[...ownedVehicles, ...sharedVehicles].find((v) => v.vin === fleet.next_due?.vin)?.nickname ??
                          [...ownedVehicles, ...sharedVehicles].find((v) => v.vin === fleet.next_due?.vin)?.model ?? ''}
                        {fleet.next_due.due_date ? ` · ${formatDateForDisplay(fleet.next_due.due_date, { month: 'short', day: 'numeric' })}` : ''}
                      </div>
                    ) : null}
                  </div>
                </div>
                <div className="grid grid-cols-2 gap-3 max-sm:hidden">
                  {[
                    { to: '/supplies', label: 'Supplies', icon: Package },
                    { to: '/poi-finder', label: 'Shops', icon: Wrench },
                    { to: '/insurance', label: 'Insurance', icon: Shield },
                    { to: '/address-book', label: 'Contacts', icon: BookUser },
                  ].map((s) => (
                    <Link key={s.to} to={s.to} className="ui-focus-ring flex flex-col justify-center gap-1 rounded-tile bg-surface px-3.5 py-2.5 shadow-card hover:bg-surface-2">
                      <s.icon size={18} className="text-(--accent-fg)" aria-hidden />
                      <span className="text-sm font-bold">{s.label}</span>
                    </Link>
                  ))}
                </div>
              </div>
            ) : null}

            <section>
              <h2 className="mb-4 font-display text-2xl font-bold">
                {t('dashboard.myVehiclesSection', { count: ownedVehicles.length })}
              </h2>
              {ownedVehicles.length > 0 ? (
                <div className={CARD_GRID}>
                  {ownedVehicles.map((vehicleStats) => (
                    <VehicleUnitScope key={vehicleStats.vin} distanceUnit={vehicleStats.distance_unit}>
                      <GarageCard
                        stats={vehicleStats}
                        next={nextByVin.get(vehicleStats.vin) ?? null}
                        selectMode={selectMode}
                        selected={selectedVins.has(vehicleStats.vin)}
                        onToggleSelect={toggleVin}
                      />
                    </VehicleUnitScope>
                  ))}
                </div>
              ) : (
                <Card padding="none">
                  <EmptyState
                    icon={CarIcon}
                    title={t('dashboard.noOwnedVehicles')}
                    description={t('dashboard.noOwnedVehiclesDesc')}
                    action={
                      <Button variant="primary" icon={Plus} onClick={() => setShowWizard(true)}>
                        {t('dashboard.addVehicle')}
                      </Button>
                    }
                  />
                </Card>
              )}
            </section>

            {showSharedSection ? (
              <section>
                <h2 className="mb-4 font-display text-2xl font-bold">
                  {t('dashboard.sharedWithMeSection', { count: sharedVehicles.length })}
                </h2>
                <div className={CARD_GRID}>
                  {sharedVehicles.map((vehicleStats) => (
                    <VehicleUnitScope key={vehicleStats.vin} distanceUnit={vehicleStats.distance_unit}>
                      <GarageCard stats={vehicleStats} next={nextByVin.get(vehicleStats.vin) ?? null} />
                    </VehicleUnitScope>
                  ))}
                </div>
              </section>
            ) : null}

            {showFamilySection ? (
              <section>
                <div className="mb-4 flex flex-wrap items-start justify-between gap-3">
                  <div>
                    <h2 className="font-display text-2xl font-bold">
                      {t('dashboard.familyFriendsSection', {
                        count: referenceVehicles.length,
                      })}
                    </h2>
                    <p className="mt-1 text-sm text-text-mute">{t('dashboard.familyFriendsSubtitle')}</p>
                  </div>
                  <Button variant="secondary" icon={Plus} onClick={() => openExternalModal()}>
                    {t('dashboard.addReferenceVehicle')}
                  </Button>
                </div>

                {showFamilyEmpty ? (
                  <Card padding="none">
                    <EmptyState
                      icon={Users}
                      title={t('dashboard.familyEmptyTitle')}
                      description={t('dashboard.familyEmptyDesc')}
                      action={
                        <Button variant="secondary" icon={Plus} onClick={() => openExternalModal()}>
                          {t('dashboard.addReferenceVehicle')}
                        </Button>
                      }
                    />
                  </Card>
                ) : (
                  <div className={CARD_GRID}>
                    {referenceVehicles.map((vehicle) => (
                      <ExternalVehicleCard
                        key={`ref-${vehicle.id}`}
                        vehicle={vehicle}
                        onClick={() => openExternalModal(vehicle)}
                      />
                    ))}
                  </div>
                )}
              </section>
            ) : null}
          </div>
        ) : (
          <div className="mx-auto max-w-lg rounded-card bg-surface p-10 text-center shadow-card">
            <CarIcon className="mx-auto h-14 w-14 text-(--accent-fg)" aria-hidden />
            <h2 className="mt-3 font-display text-2xl font-bold">{t('dashboard.noVehiclesYet')}</h2>
            <p className="mt-2 text-text-mute">{t('dashboard.getStarted')}</p>
            <div className="mt-5">
              <Button variant="primary" size="lg" icon={Plus} onClick={() => setShowWizard(true)}>
                {t('dashboard.addFirstVehicle')}
              </Button>
            </div>
          </div>
        )}
      </div>

      {showWizard && (
        <VehicleWizard
          onClose={() => setShowWizard(false)}
          onSuccess={handleVehicleCreated}
        />
      )}

      {showExternalModal && (
        <ExternalVehicleModal
          isOpen
          onClose={closeExternalModal}
          vehicle={editingExternal}
          onSaved={loadDashboard}
        />
      )}

      <BulkArchiveModal
        isOpen={showBulkArchive}
        vins={Array.from(selectedVins)}
        onClose={() => setShowBulkArchive(false)}
        onConfirm={() => {
          setSelectMode(false)
          setSelectedVins(new Set())
          void loadDashboard()
        }}
      />
    </>
  )
}
