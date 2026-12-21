/** Safety alerts, driving reports and circles (GarageTracker). */
import api from './api'

export interface SafetyEvent {
  id: number
  user_id: number
  name: string
  avatar_url: string | null
  kind: 'sos' | 'crash' | 'checkin' | 'low_battery' | 'speeding' | string
  latitude: number | null
  longitude: number | null
  message: string
  created_at: string
  resolved_at: string | null
}

export interface CircleMember {
  user_id: number
  name: string
  avatar_url: string | null
}

export interface Circle {
  id: number
  name: string
  members: CircleMember[]
}

export interface SafetySettings {
  speed_alert_kmh: number
  notify_safety_alerts: boolean
  notify_low_battery: boolean
}

export interface DrivingReport {
  user_id: number
  name: string
  days: number
  drives: number
  distance_km: number
  max_speed_kmh: number
  hard_brakes: number
  rapid_accels: number
  speeding_seconds: number
  phone_seconds: number
  score: number | null
}

export const safetyService = {
  async events(hours = 24): Promise<SafetyEvent[]> {
    return (await api.get<SafetyEvent[]>('/safety/events', { params: { hours } })).data
  },
  async sos(latitude: number | null, longitude: number | null): Promise<SafetyEvent> {
    return (await api.post<SafetyEvent>('/safety/sos', { latitude, longitude, kind: 'sos' })).data
  },
  async checkIn(latitude: number | null, longitude: number | null, message = ''): Promise<SafetyEvent> {
    return (await api.post<SafetyEvent>('/safety/checkin', { latitude, longitude, message })).data
  },
  async imOk(id: number): Promise<SafetyEvent> {
    return (await api.post<SafetyEvent>(`/safety/events/${id}/ok`)).data
  },
  async settings(): Promise<SafetySettings> {
    return (await api.get<SafetySettings>('/safety/settings')).data
  },
  async saveSettings(settings: SafetySettings): Promise<SafetySettings> {
    return (await api.put<SafetySettings>('/safety/settings', settings)).data
  },
  async report(userId: number | null, days = 7): Promise<DrivingReport> {
    return (await api.get<DrivingReport>('/driving/report', { params: { user_id: userId ?? undefined, days } })).data
  },
  async circles(): Promise<Circle[]> {
    return (await api.get<Circle[]>('/circles')).data
  },
  async createCircle(name: string): Promise<Circle> {
    return (await api.post<Circle>('/circles', { name })).data
  },
  async addMember(circleId: number, userId: number): Promise<Circle> {
    return (await api.post<Circle>(`/circles/${circleId}/members`, { user_id: userId })).data
  },
  async removeMember(circleId: number, userId: number): Promise<Circle> {
    return (await api.delete<Circle>(`/circles/${circleId}/members/${userId}`)).data
  },
  async deleteCircle(circleId: number): Promise<void> {
    await api.delete(`/circles/${circleId}`)
  },
}

/** Words for an alert's kind. */
export function safetyTitle(e: SafetyEvent): string {
  switch (e.kind) {
    case 'sos':
      return `${e.name} needs help (SOS)`
    case 'crash':
      return `${e.name}: possible crash`
    case 'checkin':
      return `${e.name} checked in`
    case 'low_battery':
      return `${e.name}'s phone battery is low`
    case 'speeding':
      return `${e.name} was speeding`
    default:
      return `${e.name}: ${e.kind}`
  }
}

export default safetyService
