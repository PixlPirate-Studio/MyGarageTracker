/**
 * The nav lists with the pages a household switched off taken out.
 * GarageTracker addition: Supplies can be hidden in Settings → System.
 *
 * Reads the shared public-settings query from the cache instead of starting
 * its own, so a menu rendered without a QueryClient (tests, error pages)
 * still works and shows everything.
 */
import { useCallback, useContext, useMemo, useSyncExternalStore } from 'react'
import { QueryClientContext } from '@tanstack/react-query'
import { publicSettingsQuery } from '../../hooks/queries/usePublicSettings'
import type { PublicSetting } from '../../utils/publicUnitDefaults'
import { isSettingOn } from '../../utils/settingSwitch'
import { DESKTOP_NAV_ITEMS, MOBILE_MORE_ITEMS, MOBILE_NAV_ITEMS, SIDE_NAV_GROUPS, type NavGroup, type NavItem } from './navItems'

export interface NavItemLists {
  desktop: NavItem[]
  mobile: NavItem[]
  more: NavItem[]
  groups: NavGroup[]
}

function useSuppliesEnabled(): boolean {
  const client = useContext(QueryClientContext)
  const subscribe = useCallback(
    (onChange: () => void) => (client ? client.getQueryCache().subscribe(onChange) : () => undefined),
    [client],
  )
  const read = useCallback((): string | null | undefined => {
    const rows = client?.getQueryData<PublicSetting[]>(publicSettingsQuery.queryKey)
    return Array.isArray(rows) ? rows.find((row) => row.key === 'supplies_enabled')?.value : undefined
  }, [client])
  const value = useSyncExternalStore(subscribe, read, read)
  // On unless the setting says off, so a slow or failed read never hides it.
  return isSettingOn(value, true)
}

export function useNavItems(): NavItemLists {
  const showSupplies = useSuppliesEnabled()
  return useMemo(() => {
    const keep = (item: NavItem): boolean => showSupplies || item.to !== '/supplies'
    return {
      desktop: DESKTOP_NAV_ITEMS.filter(keep),
      mobile: MOBILE_NAV_ITEMS.filter(keep),
      more: MOBILE_MORE_ITEMS.filter(keep),
      groups: SIDE_NAV_GROUPS.map((g) => ({ ...g, items: g.items.filter(keep) })),
    }
  }, [showSupplies])
}
