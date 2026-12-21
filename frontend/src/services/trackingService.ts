/**
 * Live tracking API client (GarageTracker addition).
 */
import api from './api'

export interface Driver {
  user_id: number
  name: string
  avatar_url: string | null
  /** Their own map icon, when uploaded (used when marker_style is "custom"). */
  marker_image_url?: string | null
  marker_style: string
  marker_icon: string
  marker_color: string | null
  seen_at: string | null
}

export interface LivePosition {
  vin: string
  nickname: string
  year: number | null
  make: string | null
  model: string | null
  vehicle_type: string | null
  latitude: number
  longitude: number
  timestamp: string
  speed_kmh: number | null
  heading: number | null
  source: string
  is_shared: boolean
  vehicle_photo_url: string | null
  driver: Driver | null
  phone_battery_pct: number | null
  at_place: string | null
}

/** A person's own latest position, from their phone. */
export interface LivePerson {
  driver: Driver
  latitude: number
  longitude: number
  timestamp: string
  speed_kmh: number | null
  battery_pct: number | null
  at_place: string | null
  /** The vehicle their last report also counted for, if any. */
  in_vin: string | null
}

export interface LivePositionsResponse {
  positions: LivePosition[]
  vehicles_without_location: number
  server_time: string
  /** Last known driver of every visible vehicle, by VIN. */
  drivers: Record<string, Driver>
  /** Everyone sharing their location who has reported. */
  people: LivePerson[]
}

export interface PhoneTracker {
  device_id: string
  label: string | null
  driver_user_id: number | null
  driver_name: string | null
  /** "always", or "driving": only counts for the vehicle while driving. */
  vehicle_mode: 'always' | 'driving' | string
  last_seen: string | null
  created_at: string
}

export interface PhoneTrackerListResponse {
  trackers: PhoneTracker[]
  livelink_enabled: boolean
  server_url: string
}

export interface PhoneTrackerCreateResponse {
  device_id: string
  label: string | null
  server_url: string
  identifier: string
}

export interface BrowserPing {
  vin: string
  latitude: number
  longitude: number
  speed_ms?: number | null
  heading?: number | null
  altitude?: number | null
}

export const trackingService = {
  async getLive(): Promise<LivePositionsResponse> {
    const response = await api.get<LivePositionsResponse>('/tracking/live')
    return response.data
  },

  async sendBrowserPing(ping: BrowserPing): Promise<void> {
    await api.post('/tracking/browser-ping', ping)
  },

  async listPhoneTrackers(vin: string): Promise<PhoneTrackerListResponse> {
    const response = await api.get<PhoneTrackerListResponse>(`/vehicles/${vin}/phone-trackers`)
    return response.data
  },

  async createPhoneTracker(
    vin: string,
    label?: string,
    driverUserId?: number | null,
  ): Promise<PhoneTrackerCreateResponse> {
    const response = await api.post<PhoneTrackerCreateResponse>(`/vehicles/${vin}/phone-trackers`, {
      label: label || null,
      driver_user_id: driverUserId ?? null,
    })
    return response.data
  },

  async setPhoneTrackerDriver(
    vin: string,
    deviceId: string,
    driverUserId: number | null,
    vehicleMode?: 'always' | 'driving',
  ): Promise<void> {
    await api.patch(`/vehicles/${vin}/phone-trackers/${deviceId}`, {
      driver_user_id: driverUserId,
      ...(vehicleMode ? { vehicle_mode: vehicleMode } : {}),
    })
  },

  async deletePhoneTracker(vin: string, deviceId: string): Promise<void> {
    await api.delete(`/vehicles/${vin}/phone-trackers/${deviceId}`)
  },
}

export default trackingService
