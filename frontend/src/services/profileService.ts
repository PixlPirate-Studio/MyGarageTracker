/**
 * Driver profile API client (GarageTracker): photo and map marker choice.
 */
import api from './api'
import type { MarkerIcon, MarkerStyle } from '../components/maps/markerAppearance'

/** Fired on window after your photo or marker changes, so the header refreshes. */
export const PROFILE_UPDATED_EVENT = 'garagetracker:profile-updated'

function announce<T>(value: T): T {
  window.dispatchEvent(new Event(PROFILE_UPDATED_EVENT))
  return value
}

export interface DriverProfile {
  user_id: number
  name: string
  avatar_url: string | null
  /** Your own map icon, when uploaded. */
  marker_image_url: string | null
  marker_style: MarkerStyle
  marker_icon: MarkerIcon
  marker_color: string | null
  share_location: boolean
  /** Your chosen display name, or null when the account name is used. */
  display_name: string | null
  /** The account's own name (full name, else login). */
  account_name: string
}

export interface MyTracker {
  device_id: string
  label: string | null
  vin: string | null
  vehicle_name: string | null
  last_seen: string | null
}

export interface MyTrackerCreated {
  device_id: string
  server_url: string
  identifier: string
}

export interface Person {
  user_id: number
  name: string
  avatar_url: string | null
}

export const profileService = {
  async getMine(): Promise<DriverProfile> {
    return (await api.get<DriverProfile>('/profile/me')).data
  },

  async updateMarker(style: MarkerStyle, icon: MarkerIcon, color: string | null): Promise<DriverProfile> {
    return announce(
      (
        await api.put<DriverProfile>('/profile/me/marker', {
          marker_style: style,
          marker_icon: icon,
          marker_color: color,
        })
      ).data,
    )
  },

  async uploadAvatar(file: File): Promise<DriverProfile> {
    const form = new FormData()
    form.append('file', file)
    return announce(
      (
        await api.post<DriverProfile>('/profile/me/avatar', form, {
          headers: { 'Content-Type': 'multipart/form-data' },
        })
      ).data,
    )
  },

  /** A picture just for the map (transparent PNGs stay transparent). */
  async uploadMarkerImage(file: File): Promise<DriverProfile> {
    const form = new FormData()
    form.append('file', file)
    return announce(
      (
        await api.post<DriverProfile>('/profile/me/marker-image', form, {
          headers: { 'Content-Type': 'multipart/form-data' },
        })
      ).data,
    )
  },

  async removeMarkerImage(): Promise<DriverProfile> {
    return announce((await api.delete<DriverProfile>('/profile/me/marker-image')).data)
  },

  async removeAvatar(): Promise<DriverProfile> {
    return announce((await api.delete<DriverProfile>('/profile/me/avatar')).data)
  },

  /** Change the name others see. Blank goes back to the account name. Never touches the login. */
  async setDisplayName(name: string): Promise<DriverProfile> {
    return announce((await api.put<DriverProfile>('/profile/me/name', { display_name: name.trim() || null })).data)
  },

  async setSharing(share: boolean): Promise<DriverProfile> {
    return announce((await api.put<DriverProfile>('/profile/me/sharing', { share_location: share })).data)
  },

  async myTrackers(): Promise<MyTracker[]> {
    return (await api.get<MyTracker[]>('/profile/me/trackers')).data
  },

  async createMyTracker(label?: string): Promise<MyTrackerCreated> {
    return (await api.post<MyTrackerCreated>('/profile/me/trackers', { label: label || null })).data
  },

  async deleteMyTracker(deviceId: string): Promise<void> {
    await api.delete(`/profile/me/trackers/${deviceId}`)
  },

  async listPeople(): Promise<Person[]> {
    return (await api.get<{ people: Person[] }>('/profile/people')).data.people ?? []
  },
}

export default profileService
