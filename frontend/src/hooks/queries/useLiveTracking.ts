/**
 * The live map data, shared (GarageTracker): the dashboard map polls it, and
 * each vehicle tile reads the same cached answer for its driver circle.
 */
import { queryOptions, QueryClientContext } from '@tanstack/react-query'
import { useCallback, useContext, useSyncExternalStore } from 'react'
import { trackingService, type Driver, type LivePositionsResponse } from '@/services/trackingService'

export const LIVE_REFRESH_MS = 15_000

export const liveTrackingQuery = queryOptions({
  queryKey: ['tracking', 'live'] as const,
  queryFn: () => trackingService.getLive(),
  refetchInterval: LIVE_REFRESH_MS,
  refetchIntervalInBackground: false,
  staleTime: 10_000,
  retry: false,
})

/** The last known driver of one vehicle, from the cache. Never fetches, and
 *  works without a QueryClient (it then simply has no driver). */
export function useVehicleDriver(vin: string): Driver | null {
  const client = useContext(QueryClientContext)
  const subscribe = useCallback(
    (onChange: () => void) => (client ? client.getQueryCache().subscribe(onChange) : () => undefined),
    [client],
  )
  const read = useCallback((): Driver | null => {
    const data = client?.getQueryData<LivePositionsResponse>(liveTrackingQuery.queryKey)
    return data?.drivers?.[vin] ?? null
  }, [client, vin])
  return useSyncExternalStore(subscribe, read, read)
}
