/**
 * Shared layout for authentication pages (Login, Register).
 * Provides centered card with logo header and version footer.
 */

import { Car } from 'lucide-react'
import { useTranslation } from 'react-i18next'
import { useAppVersion } from '../hooks/useAppVersion'

interface AuthPageLayoutProps {
  subtitle: string
  headerExtra?: React.ReactNode
  footerExtra?: React.ReactNode
  children: React.ReactNode
  className?: string
}

export default function AuthPageLayout({
  subtitle,
  headerExtra,
  footerExtra,
  children,
  className = '',
}: AuthPageLayoutProps) {
  const { t } = useTranslation('common')
  const version = useAppVersion()

  return (
    <div className={`relative min-h-screen overflow-hidden bg-garage-bg flex items-center justify-center px-4 ${className}`}>
      {/* A soft blue glow behind the card, like the app's welcome screen. */}
      <div aria-hidden className="pointer-events-none absolute -top-48 left-1/2 h-[520px] w-[820px] -translate-x-1/2 rounded-full bg-[#3f7be0]/25 blur-[120px]" />
      <div className="relative w-full max-w-md">
        {/* Logo and Header */}
        <div className="text-center mb-8">
          <div className="flex justify-center mb-4">
            <div className="flex h-20 w-20 items-center justify-center rounded-[26px] bg-(--accent-solid) text-(--accent-on-solid) shadow-accent">
              <Car className="h-11 w-11" strokeWidth={1.8} />
            </div>
          </div>
          <h1 className="font-display text-4xl font-bold text-garage-text mb-2">
            {/* Accent falls on "Garage", matching the wordmark in shell/Logo.tsx. */}
            {/* i18n-exempt — product brand name, identical in every locale */}
            <span className="text-(--accent)">Garage</span>Tracker
          </h1>
          <p className="text-garage-text-muted">{subtitle}</p>
          {headerExtra}
        </div>

        {/* Form Card */}
        <div className="rounded-[28px] border border-border-soft bg-garage-surface p-5 shadow-card sm:p-7 md:p-8">
          {children}
        </div>

        {/* Footer Links */}
        {footerExtra}

        {/* Version Footer */}
        <div className="mt-8 text-center text-xs text-garage-text-muted">
          GarageTracker v{version} &bull; {t('auth.tagline')}
        </div>
      </div>
    </div>
  )
}
