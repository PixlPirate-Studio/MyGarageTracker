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
        `ui-focus-ring group flex items-center gap-3 rounded-row px-2.5 py-2 text-[15px] transition-colors ${
          isActive ? 'bg-(--accent-soft) font-bold text-text' : 'font-semibold text-text-mid hover:bg-surface-2 hover:text-text'
        }`
      }
    >
      {({ isActive }) => (
        <>
          <span
            className={`flex h-9 w-9 flex-none items-center justify-center rounded-icon transition-colors ${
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
      <div className="px-5 pt-5 pb-4">
        <Logo />
      </div>
      <nav aria-label={t('mainNav')} className="flex-1 space-y-6 overflow-y-auto px-3 pb-4">
        {groups.map((g) => (
          <div key={g.labelKey}>
            <div className="mb-1.5 px-2.5 text-xs font-extrabold tracking-[0.08em] text-text-mute uppercase">{t(g.labelKey)}</div>
            <div className="space-y-0.5">
              {g.items.map((item) => (
                <Row key={item.to} item={item} label={t(item.labelKey)} />
              ))}
            </div>
          </div>
        ))}
      </nav>
      <div className="space-y-0.5 border-t border-hair px-3 py-3">
        <Row item={{ to: '/settings', icon: Settings, labelKey: 'nav:settings' }} label={t('settings')} />
        <Row item={{ to: '/about', icon: Info, labelKey: 'nav:about' }} label={t('about')} />
        {version ? <div className="px-2.5 pt-2 text-xs text-text-mute">v{version}</div> : null}
      </div>
    </aside>
  )
}
