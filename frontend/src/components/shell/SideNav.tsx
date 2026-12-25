import { NavLink } from 'react-router-dom'
import { useTranslation } from 'react-i18next'
import { Info, Settings } from 'lucide-react'
import Logo from './Logo'
import { useNavItems } from './useNavItems'
import { useAppVersion } from '../../hooks/useAppVersion'
import type { NavItem } from './navItems'

/**
 * The computer sidebar, in the app's look: rounded rows with an icon in a
 * soft square, grouped like the app's tabs (Family, then Garage). Phones use
 * the bottom tab bar instead.
 */
function Row({ item, label }: { item: NavItem; label: string }) {
  const Icon = item.icon
  return (
    <NavLink
      to={item.to}
      end={item.to === '/'}
      className={({ isActive }) =>
        `ui-focus-ring group flex items-center gap-3 rounded-row px-2.5 py-2 text-[15px] transition-colors [@media(max-height:820px)]:py-1 [@media(max-height:820px)]:text-[14px] ${
          isActive ? 'bg-(--accent-soft) font-bold text-text' : 'font-semibold text-text-mid hover:bg-surface-2 hover:text-text'
        }`
      }
    >
      {({ isActive }) => (
        <>
          <span
            className={`flex h-9 w-9 flex-none items-center justify-center rounded-icon transition-colors [@media(max-height:820px)]:h-7 [@media(max-height:820px)]:w-7 ${
              isActive ? 'bg-(--accent-solid) text-(--accent-on-solid)' : 'bg-surface-2 text-(--accent-fg) group-hover:bg-surface-3'
            }`}
          >
            <Icon aria-hidden="true" className="h-[18px] w-[18px]" />
          </span>
          <span className="truncate">{label}</span>
        </>
      )}
    </NavLink>
  )
}

export default function SideNav() {
  const { t } = useTranslation('nav')
  const { groups } = useNavItems()
  const version = useAppVersion()
  return (
    <aside
      data-nav="side"
      className="fixed inset-y-0 left-0 z-nav hidden w-[248px] flex-col border-r border-hair bg-(--color-nav) pt-safe-top backdrop-blur-[12px] md:flex"
    >
      <div className="px-5 pt-5 pb-4 [@media(max-height:820px)]:pt-3 [@media(max-height:820px)]:pb-2">
        <Logo />
      </div>
      {/* Everything below the logo scrolls together on a short window, and a
          fade at the bottom shows there's more. */}
      <div className="relative min-h-0 flex-1">
        <div className="h-full overflow-y-auto px-3 pb-6">
          <nav aria-label={t('mainNav')} className="space-y-5 [@media(max-height:820px)]:space-y-3">
            {groups.map((g) => (
              <div key={g.labelKey}>
                <div className="mb-1.5 px-2.5 text-xs font-extrabold tracking-[0.08em] text-text-mute uppercase [@media(max-height:820px)]:mb-0.5">{t(g.labelKey)}</div>
                <div className="space-y-0.5">
                  {g.items.map((item) => (
                    <Row key={item.to} item={item} label={t(item.labelKey)} />
                  ))}
                </div>
              </div>
            ))}
          </nav>
          <div className="mt-5 space-y-0.5 border-t border-hair pt-3 [@media(max-height:820px)]:mt-3">
            <Row item={{ to: '/settings', icon: Settings, labelKey: 'nav:settings' }} label={t('settings')} />
            <Row item={{ to: '/about', icon: Info, labelKey: 'nav:about' }} label={t('about')} />
            {version ? <div className="px-2.5 pt-2 text-xs text-text-mute">v{version}</div> : null}
          </div>
        </div>
        <div aria-hidden className="pointer-events-none absolute inset-x-0 bottom-0 h-8 bg-linear-to-t from-(--color-nav) to-transparent" />
      </div>
    </aside>
  )
}
