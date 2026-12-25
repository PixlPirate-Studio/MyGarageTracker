import { Outlet } from 'react-router-dom'
import OfflineBanner from './OfflineBanner'
import TopNav from './shell/TopNav'
import SideNav from './shell/SideNav'
import MobileTabBar from './shell/MobileTabBar'

/**
 * App chrome, laid out like the app on a bigger screen: a sidebar of pages on
 * the left (computer), a slim top bar for search and your account, and the
 * bottom tab bar on a phone. On phone the root pads by the fixed tab bar's
 * full height so it never covers content.
 */
export default function Layout() {
  return (
    <div className="flex min-h-screen flex-col pb-[calc(65px+var(--spacing-safe-bottom))] md:pb-0 md:pl-[248px]">
      <SideNav />
      <TopNav />
      <OfflineBanner />
      <main className="flex-1">
        <Outlet />
      </main>
      <MobileTabBar />
    </div>
  )
}
