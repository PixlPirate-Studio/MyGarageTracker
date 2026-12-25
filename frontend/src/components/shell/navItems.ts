import { BarChart3, BookUser, Calendar, Car, Map, MapPin, MapPinned, Navigation, Package, Route, Settings, Shield, ShieldAlert, Users } from 'lucide-react'
import type { IconType } from '../ui/types'

export interface NavItem {
  to: string
  /** Consumed ONLY by MobileTabBar. The inline/stacked desktop links render
   *  text-only (prototype §C2). Kept required so one NavItem type serves both
   *  lists rather than splitting into two shapes. */
  icon: IconType
  /** Namespace-qualified so validate-i18n-usage resolves it from this
   *  binding-less module (G5). Read back as t(item.labelKey). */
  labelKey: string
}

/** Desktop / inline / hamburger nav — DESKTOP keys. Order per digest §A1. */
export const DESKTOP_NAV_ITEMS: NavItem[] = [
  { to: '/', icon: Map, labelKey: 'nav:familyMap' },
  { to: '/garage', icon: Car, labelKey: 'nav:garage' },
  { to: '/safety', icon: ShieldAlert, labelKey: 'nav:safety' },
  { to: '/analytics', icon: BarChart3, labelKey: 'nav:analytics' },
  { to: '/address-book', icon: BookUser, labelKey: 'nav:addressBook' },
  { to: '/supplies', icon: Package, labelKey: 'nav:supplies' },
  { to: '/insurance', icon: Shield, labelKey: 'nav:insurance' },
  { to: '/poi-finder', icon: MapPin, labelKey: 'nav:findPOI' },
  { to: '/calendar', icon: Calendar, labelKey: 'nav:calendar' },
  { to: '/timeline', icon: Route, labelKey: 'nav:timeline' },
  { to: '/places', icon: MapPinned, labelKey: 'nav:places' },
  { to: '/circles', icon: Users, labelKey: 'nav:circles' },
  { to: '/track', icon: Navigation, labelKey: 'nav:shareLocation' },
]

/** Phone tab bar (D1): four tabs, then More. Mobile keys, so do NOT harmonize
 *  with the desktop ones (G6). Eight tabs never fit a 360px phone. */
export const MOBILE_NAV_ITEMS: NavItem[] = [
  { to: '/', icon: Map, labelKey: 'nav:map' },
  { to: '/garage', icon: Car, labelKey: 'nav:garage' },
  { to: '/safety', icon: ShieldAlert, labelKey: 'nav:safety' },
  { to: '/calendar', icon: Calendar, labelKey: 'nav:calendar' },
]

/** What the phone bar's More drawer lists. More lights up on any of these. */
export const MOBILE_MORE_ITEMS: NavItem[] = [
  { to: '/analytics', icon: BarChart3, labelKey: 'nav:analytics' },
  { to: '/supplies', icon: Package, labelKey: 'nav:supplies' },
  { to: '/address-book', icon: BookUser, labelKey: 'nav:contacts' },
  { to: '/insurance', icon: Shield, labelKey: 'nav:insurance' },
  { to: '/poi-finder', icon: MapPin, labelKey: 'nav:poi' },
  { to: '/timeline', icon: Route, labelKey: 'nav:timeline' },
  { to: '/places', icon: MapPinned, labelKey: 'nav:places' },
  { to: '/circles', icon: Users, labelKey: 'nav:circles' },
  { to: '/track', icon: Navigation, labelKey: 'nav:shareLocation' },
  { to: '/settings', icon: Settings, labelKey: 'nav:settings' },
]

/** The sidebar on a computer, in groups like the app's tabs. */
export interface NavGroup {
  /** nav: key for the group's heading. */
  labelKey: string
  items: NavItem[]
}

export const SIDE_NAV_GROUPS: NavGroup[] = [
  {
    labelKey: 'nav:groupFamily',
    items: [
      { to: '/', icon: Map, labelKey: 'nav:familyMap' },
      { to: '/safety', icon: ShieldAlert, labelKey: 'nav:safety' },
      { to: '/places', icon: MapPinned, labelKey: 'nav:places' },
      { to: '/timeline', icon: Route, labelKey: 'nav:timeline' },
      { to: '/circles', icon: Users, labelKey: 'nav:circles' },
      { to: '/track', icon: Navigation, labelKey: 'nav:shareLocation' },
    ],
  },
  {
    labelKey: 'nav:groupGarage',
    items: [
      { to: '/garage', icon: Car, labelKey: 'nav:garage' },
      { to: '/calendar', icon: Calendar, labelKey: 'nav:calendar' },
      { to: '/analytics', icon: BarChart3, labelKey: 'nav:analytics' },
      { to: '/supplies', icon: Package, labelKey: 'nav:supplies' },
      { to: '/insurance', icon: Shield, labelKey: 'nav:insurance' },
      { to: '/address-book', icon: BookUser, labelKey: 'nav:addressBook' },
      { to: '/poi-finder', icon: MapPin, labelKey: 'nav:findPOI' },
    ],
  },
]
