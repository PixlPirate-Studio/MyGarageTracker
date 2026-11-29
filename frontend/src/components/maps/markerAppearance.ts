/**
 * How a vehicle looks on the live map (GarageTracker).
 *
 * The driver chooses one of five styles: their photo, an avatar (initials),
 * the vehicle's photo, the vehicle make, or a vehicle icon in a colour. The
 * map markers (plain DOM, for MapLibre) and the settings preview (React)
 * both read the same choices from here, so they always match.
 */
import type { Driver } from '../../services/trackingService'

export type MarkerStyle = 'photo' | 'avatar' | 'vehicle_photo' | 'make' | 'icon'
export type MarkerIcon = 'auto' | 'car' | 'truck' | 'suv' | 'motorcycle' | 'van'

export const MARKER_STYLES: { id: MarkerStyle; title: string; hint: string }[] = [
  { id: 'photo', title: 'My photo', hint: 'Your face on the map' },
  { id: 'avatar', title: 'Avatar', hint: 'Your initials in a colour' },
  { id: 'vehicle_photo', title: 'Vehicle photo', hint: 'The main photo of the vehicle' },
  { id: 'make', title: 'Vehicle make', hint: 'A badge with the brand name, like GMC' },
  { id: 'icon', title: 'Vehicle icon', hint: 'A car, truck, SUV, bike or van' },
]

export const ICON_PATHS: Record<Exclude<MarkerIcon, 'auto'>, string> = {
  car: 'M3 16v-3l2-5h14l2 5v3H3zM7 16v2M17 16v2',
  truck: 'M2 16V8h11v8M13 11h5l3 3v2h-8M6 18a1.5 1.5 0 1 0 0-.1M17 18a1.5 1.5 0 1 0 0-.1',
  suv: 'M2 16v-4l2-5h13l4 5v4H2zM6 16v2M17 16v2M8 7v5M14 7v5',
  motorcycle: 'M5 17a3 3 0 1 0 0-.1M19 17a3 3 0 1 0 0-.1M5 17l5-6h5l4 6M13 7h3',
  van: 'M2 16V7h13l6 5v4H2zM6 16v2M17 16v2M15 7v5',
}

export const ICON_LABELS: Record<Exclude<MarkerIcon, 'auto'>, string> = {
  car: 'Car',
  truck: 'Truck',
  suv: 'SUV',
  motorcycle: 'Motorcycle',
  van: 'Van',
}

// Marker colours are data-encoding (which vehicle or person is which).
export const MARKER_COLORS = ['#2563eb', '#dc2626', '#16a34a', '#ea580c', '#7c3aed', '#0891b2', '#db2777', '#4b5563']

export function iconPathFor(icon: MarkerIcon, vehicleType: string | null): string {
  if (icon !== 'auto') return ICON_PATHS[icon]
  const type = (vehicleType ?? '').toLowerCase()
  if (type.includes('truck')) return ICON_PATHS.truck
  if (type.includes('motor')) return ICON_PATHS.motorcycle
  if (type.includes('van')) return ICON_PATHS.van
  if (type.includes('suv')) return ICON_PATHS.suv
  return ICON_PATHS.car
}

export function initials(name: string): string {
  const parts = name.trim().split(/\s+/).filter(Boolean)
  if (parts.length === 0) return '?'
  const first = parts[0][0] ?? ''
  const last = parts.length > 1 ? (parts[parts.length - 1][0] ?? '') : ''
  return (first + last).toUpperCase()
}

/** What one marker should draw, worked out from the driver's choice and what's available. */
export interface MarkerLook {
  kind: 'image' | 'initials' | 'text' | 'icon'
  /** Round for people, rounded square for a vehicle photo or make badge. */
  shape: 'circle' | 'rounded'
  color: string
  imageUrl?: string
  text?: string
  iconPath?: string
}

export function resolveLook(options: {
  driver: Driver | null | undefined
  vehicleType: string | null
  vehicleMake: string | null
  vehiclePhotoUrl: string | null | undefined
  fallbackColor: string
}): MarkerLook {
  const { driver, vehicleType, vehicleMake, vehiclePhotoUrl, fallbackColor } = options
  const style = (driver?.marker_style ?? 'icon') as MarkerStyle
  const icon = (driver?.marker_icon ?? 'auto') as MarkerIcon
  const color = driver?.marker_color || fallbackColor
  const iconLook: MarkerLook = { kind: 'icon', shape: 'circle', color, iconPath: iconPathFor(icon, vehicleType) }

  switch (style) {
    case 'photo':
      if (driver?.avatar_url) return { kind: 'image', shape: 'circle', color, imageUrl: driver.avatar_url }
      if (driver) return { kind: 'initials', shape: 'circle', color, text: initials(driver.name) }
      return iconLook
    case 'avatar':
      return driver ? { kind: 'initials', shape: 'circle', color, text: initials(driver.name) } : iconLook
    case 'vehicle_photo':
      return vehiclePhotoUrl ? { kind: 'image', shape: 'rounded', color, imageUrl: vehiclePhotoUrl } : iconLook
    case 'make':
      return vehicleMake
        ? { kind: 'text', shape: 'rounded', color, text: vehicleMake.toUpperCase().slice(0, 10) }
        : iconLook
    default:
      return iconLook
  }
}
