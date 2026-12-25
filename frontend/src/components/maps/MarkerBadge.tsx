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
  const custom = look.kind === 'custom'
  const logo = look.kind === 'logo'
  const style = {
    width: wide ? 'auto' : inner,
    minWidth: inner,
    height: inner,
    padding: wide ? `0 ${Math.round(inner / 4)}px` : 0,
    borderRadius: look.shape === 'circle' ? '9999px' : `${Math.round(inner / 4)}px`,
    border: custom ? 'none' : `${ring}px solid ${logo ? look.color : '#fff'}`,
    background: custom ? 'transparent' : logo ? '#fff' : look.color,
  }
  return (
    <span
      role="img"
      aria-label={label ?? 'Map marker'}
      className={`inline-flex flex-none items-center justify-center overflow-hidden ${custom ? '' : 'shadow-md'}`}
      style={style}
    >
      {(look.kind === 'image' || custom || logo) && look.imageUrl ? (
        <img
          src={withBase(look.imageUrl)}
          alt=""
          className={`h-full w-full ${custom || logo ? 'object-contain' : 'object-cover'} ${logo ? 'p-[14%]' : ''}`}
        />
      ) : look.kind === 'icon' && look.iconUrl ? (
        <img
          src={look.iconUrl}
          alt=""
          aria-hidden="true"
          style={{ width: Math.round(inner * 0.62), height: Math.round(inner * 0.62) }}
          className="object-contain"
        />
      ) : (
        <span className="font-bold leading-none text-white" style={{ fontSize: Math.round(inner * 0.38) }}>
          {look.text}
        </span>
      )}
    </span>
  )
}
