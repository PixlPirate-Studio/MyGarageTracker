import Logo from './Logo'
import RightCluster from './RightCluster'

/**
 * The slim top bar. On a computer the pages live in the sidebar (SideNav), so
 * this only holds search, notifications and your account. On a phone it shows
 * the logo too, and the pages are in the bottom tab bar.
 */
export default function TopNav() {
  return (
    <header className="sticky top-0 z-nav border-b border-hair bg-(--color-nav) pt-safe-top pr-safe-right pl-safe-left backdrop-blur-[12px]">
      <div data-nav-row="" className="flex h-[62px] items-center gap-4 px-[clamp(16px,3vw,30px)]">
        <div className="md:hidden">
          <Logo />
        </div>
        <div data-nav-cluster="" className="ml-auto flex items-center gap-2">
          <RightCluster />
        </div>
      </div>
    </header>
  )
}
