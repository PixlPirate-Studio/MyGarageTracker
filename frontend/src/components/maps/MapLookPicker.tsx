/** Small buttons under a map to pick its look (GarageTracker). */
import type { ReactElement } from 'react'
import { MAP_LOOKS, useMapLook } from './mapStyles'

export default function MapLookPicker({ className = '' }: { className?: string }): ReactElement {
  const [look, setLook] = useMapLook()
  return (
    <div role="group" aria-label="Map look" className={`flex flex-wrap gap-1.5 ${className}`}>
      {MAP_LOOKS.map((option) => (
        <button
          key={option.id}
          type="button"
          aria-pressed={look === option.id}
          onClick={() => setLook(option.id)}
          title={option.id === 'auto' ? 'Light or dark, following the site theme' : undefined}
          className={`min-h-9 rounded-full border px-2.5 text-xs font-medium ${
            look === option.id
              ? 'border-primary bg-primary/15 text-garage-text'
              : 'border-garage-border bg-garage-surface text-garage-text-muted hover:text-garage-text'
          }`}
        >
          {option.label}
        </button>
      ))}
    </div>
  )
}
