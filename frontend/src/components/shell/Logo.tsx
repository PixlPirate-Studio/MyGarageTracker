import { Link } from 'react-router-dom'
import MarkerMark from './MarkerMark'

/**
 * The GarageTracker lockup: the app's map marker, and the
 * wordmark in the display font, like the app's titles.
 */
export default function Logo() {
  return (
    <Link to="/" className="flex flex-none items-center gap-2.5">
      <MarkerMark size={36} className="drop-shadow-md" />
      <span className="font-display text-[19px] font-bold tracking-[-0.01em] text-text">
        {/* i18n-exempt -- brand name (GarageTracker), not translated across locales */}
        <span className="text-(--accent)">Garage</span>Tracker</span>
    </Link>
  )
}
