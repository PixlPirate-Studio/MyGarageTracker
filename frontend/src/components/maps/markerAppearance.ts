/**
 * How a vehicle looks on the live map (GarageTracker).
 *
 * The driver chooses one of five styles: their photo, their own map icon (a
 * picture just for the map), an avatar (initials), the vehicle's photo, or an
 * icon in a colour, or the vehicle's make as text (like "GMC") in a colour. The
 * map markers (plain DOM, for MapLibre) and the settings preview (React)
 * both read the same choices from here, so they always match.
 */
import { findMake } from '../../services/carCatalogService'
import type { Driver } from '../../services/trackingService'
import { withBase } from '../../utils/basePath'

export type MarkerStyle = 'photo' | 'custom' | 'avatar' | 'vehicle_photo' | 'make' | 'icon'
export type MarkerIcon = 'auto' | 'car' | 'truck' | 'suv' | 'motorcycle' | 'van' | 'bus' | 'bicycle' | 'walk'

export const MARKER_STYLES: { id: MarkerStyle; title: string; hint: string }[] = [
  { id: 'photo', title: 'My photo', hint: 'Your face on the map' },
  { id: 'custom', title: 'My own icon', hint: 'A picture just for the map' },
  { id: 'avatar', title: 'Avatar', hint: 'Your initials in a colour' },
  { id: 'vehicle_photo', title: 'Vehicle photo', hint: 'The main photo of the vehicle' },
  { id: 'make', title: 'Vehicle make', hint: 'The make as text, like GMC, in a color' },
  { id: 'icon', title: 'Icon', hint: 'A car, truck, SUV, van, bike, bus or walking' },
]

/** White icon pictures in public/map-icons, drawn on the marker's colour. */
const ICON_FILES: Record<Exclude<MarkerIcon, 'auto'>, string> = {
  car: 'car',
  truck: 'pickup',
  suv: 'suv',
  van: 'van',
  motorcycle: 'motorcycle',
  bus: 'bus',
  bicycle: 'bicycle',
  walk: 'walk',
}

export const ICON_KEYS = Object.keys(ICON_FILES) as Array<Exclude<MarkerIcon, 'auto'>>

export const ICON_LABELS: Record<Exclude<MarkerIcon, 'auto'>, string> = {
  car: 'Car',
  truck: 'Truck',
  suv: 'SUV',
  van: 'Van',
  motorcycle: 'Motorcycle',
  bus: 'Bus',
  bicycle: 'Bicycle',
  walk: 'Walking',
}

export function iconUrl(icon: Exclude<MarkerIcon, 'auto'>): string {
  return withBase(`/map-icons/${ICON_FILES[icon]}.png`)
}

// Marker colours are data-encoding (which vehicle or person is which).
export const MARKER_COLORS = ['#2563eb', '#dc2626', '#16a34a', '#ea580c', '#7c3aed', '#0891b2', '#db2777', '#4b5563']

export function iconUrlFor(icon: MarkerIcon, vehicleType: string | null): string {
  if (icon !== 'auto' && icon in ICON_FILES) return iconUrl(icon)
  const type = (vehicleType ?? '').toLowerCase()
  if (type.includes('truck') || type.includes('pickup')) return iconUrl('truck')
  if (type.includes('motor')) return iconUrl('motorcycle')
  if (type.includes('bus') || type.includes('rv')) return iconUrl('bus')
  if (type.includes('van')) return iconUrl('van')
  if (type.includes('suv')) return iconUrl('suv')
  return iconUrl('car')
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
  /** custom: the person's own map icon, drawn as-is (transparency kept). */
  kind: 'image' | 'custom' | 'initials' | 'text' | 'icon' | 'logo'
  /** Round for people, rounded square for a vehicle photo or make badge. */
  shape: 'circle' | 'rounded'
  color: string
  imageUrl?: string
  text?: string
  iconUrl?: string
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
  const iconLook: MarkerLook = { kind: 'icon', shape: 'circle', color, iconUrl: iconUrlFor(icon, vehicleType) }

  switch (style) {
    case 'custom':
      if (driver?.marker_image_url) return { kind: 'custom', shape: 'circle', color, imageUrl: driver.marker_image_url }
      if (driver?.avatar_url) return { kind: 'image', shape: 'circle', color, imageUrl: driver.avatar_url }
      return driver ? { kind: 'initials', shape: 'circle', color, text: initials(driver.name) } : iconLook
    case 'photo':
      if (driver?.avatar_url) return { kind: 'image', shape: 'circle', color, imageUrl: driver.avatar_url }
      if (driver) return { kind: 'initials', shape: 'circle', color, text: initials(driver.name) }
      return iconLook
    case 'avatar':
      return driver ? { kind: 'initials', shape: 'circle', color, text: initials(driver.name) } : iconLook
    case 'vehicle_photo':
      return vehiclePhotoUrl ? { kind: 'image', shape: 'rounded', color, imageUrl: vehiclePhotoUrl } : iconLook
    case 'make': {
      if (!vehicleMake) return iconLook
      // The real brand logo (bundled), else the make as text.
      const logo = findMake(vehicleMake)?.logo
      return logo
        ? { kind: 'logo', shape: 'circle', color, imageUrl: `/brand-logos/${logo}.png` }
        : { kind: 'text', shape: 'rounded', color, text: vehicleMake.toUpperCase() }
    }
    default:
      return iconLook
  }
}
