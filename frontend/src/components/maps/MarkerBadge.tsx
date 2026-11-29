/**
 * A map marker badge drawn with React, for previews (GarageTracker).
 * The live map draws the same look with plain DOM (see LiveMapBanner).
 */
import type { ReactElement } from 'react'
import { withBase } from '../../utils/basePath'
import type { MarkerLook } from './markerAppearance'

interface Props {
  look: MarkerLook
  size?: number
  label?: string
}

export default function MarkerBadge({ look, size = 44, label }: Props): ReactElement {
  const ring = Math.max(2, Math.round(size / 14))
  const inner = size - ring * 2
  const wide = look.kind === 'text'
  const style = {
    width: wide ? 'auto' : inner,
    minWidth: inner,
    height: inner,
    padding: wide ? `0 ${Math.round(inner / 4)}px` : 0,
    borderRadius: look.shape === 'circle' ? '9999px' : `${Math.round(inner / 4)}px`,
    border: `${ring}px solid #fff`,
    background: look.color,
  }
  return (
    <span
      role="img"
      aria-label={label ?? 'Map marker'}
      className="inline-flex flex-none items-center justify-center overflow-hidden shadow-md"
      style={style}
    >
      {look.kind === 'image' && look.imageUrl ? (
        <img src={withBase(look.imageUrl)} alt="" className="h-full w-full object-cover" />
      ) : look.kind === 'icon' ? (
        <svg
          aria-hidden="true"
          width={Math.round(inner * 0.55)}
          height={Math.round(inner * 0.55)}
          viewBox="0 0 24 24"
          fill="none"
          stroke="#fff"
          strokeWidth={2}
          strokeLinecap="round"
          strokeLinejoin="round"
        >
          <path d={look.iconPath} />
        </svg>
      ) : (
        <span className="font-bold leading-none text-white" style={{ fontSize: Math.round(inner * 0.38) }}>
          {look.text}
        </span>
      )}
    </span>
  )
}
