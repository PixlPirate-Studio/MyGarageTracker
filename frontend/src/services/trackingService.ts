/**
 * Live tracking API client (My Garage Tracker addition).
 */
import api from './api'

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
}

export interface LivePositionsResponse {
  positions: LivePosition[]
  vehicles_without_location: number
  server_time: string
}

export interface PhoneTracker {
  device_id: string
  label: string | null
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

  async createPhoneTracker(vin: string, label?: string): Promise<PhoneTrackerCreateResponse> {
    const response = await api.post<PhoneTrackerCreateResponse>(`/vehicles/${vin}/phone-trackers`, {
      label: label || null,
    })
    return response.data
  },

  async deletePhoneTracker(vin: string, deviceId: string): Promise<void> {
    await api.delete(`/vehicles/${vin}/phone-trackers/${deviceId}`)
  },
}

export default trackingService
