/**
 * A real brand logo from the site's own bundled set (public/brand-logos), or
 * nothing when there isn't one for that make.
 */
import type { ReactElement } from 'react'
import { findMake, logoUrl } from '../../services/carCatalogService'

export default function BrandLogo({ make, size = 40, className = '' }: { make: string | null | undefined; size?: number; className?: string }): ReactElement | null {
  const logo = findMake(make)?.logo
  if (!logo) return null
  return (
    <span
      className={`flex flex-none items-center justify-center rounded-full bg-white shadow-md ${className}`}
      style={{ width: size, height: size }}
    >
      <img src={logoUrl(logo.replace(/\.png$/, ''))} alt={make ?? ''} className="object-contain" style={{ width: size * 0.7, height: size * 0.7 }} />
    </span>
  )
}
