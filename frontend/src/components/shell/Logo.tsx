import { Link } from 'react-router-dom'

/**
 * The GarageTracker lockup: a blue rounded tile with a car outline, and the
 * wordmark in the display font, like the app's titles.
 */
export default function Logo() {
  return (
    <Link to="/" className="flex flex-none items-center gap-2.5">
      <span className="flex h-[34px] w-[34px] items-center justify-center rounded-[11px] bg-(--accent-solid) text-(--accent-on-solid) shadow-accent">
        <svg
          aria-hidden="true"
          width="20"
          height="20"
          viewBox="0 0 24 24"
          fill="none"
          stroke="currentColor"
          strokeWidth="1.9"
          strokeLinecap="round"
          strokeLinejoin="round"
        >
          <path d="M3 13l2-5a3 3 0 0 1 3-2h8a3 3 0 0 1 3 2l2 5" />
          <path d="M3 13h18v4a1 1 0 0 1-1 1h-2a1 1 0 0 1-1-1v-1H7v1a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1z" />
          <circle cx="7.5" cy="15.5" r="1" />
          <circle cx="16.5" cy="15.5" r="1" />
        </svg>
      </span>
      <span className="font-display text-[19px] font-bold tracking-[-0.01em] text-text">
        {/* i18n-exempt -- brand name (GarageTracker), not translated across locales */}
        <span className="text-(--accent)">Garage</span>Tracker</span>
    </Link>
  )
}
