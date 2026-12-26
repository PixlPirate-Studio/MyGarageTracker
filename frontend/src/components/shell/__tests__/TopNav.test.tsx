import { describe, it, expect, vi } from 'vitest'
import { render, screen, within } from '@testing-library/react'
import { MemoryRouter } from 'react-router-dom'
import { QueryClient, QueryClientProvider } from '@tanstack/react-query'
import * as ThemeContext from '../../../contexts/ThemeContext'
import * as AuthContext from '../../../contexts/AuthContext'
import TopNav from '../TopNav'
import SideNav from '../SideNav'

vi.mock('../../../contexts/ThemeContext')
vi.mock('../../../contexts/AuthContext')
// QuickSettingsDrawer (a descendant via RightCluster) reads useAccent; stub it.
vi.mock('../../../contexts/AccentContext', () => ({
  useAccent: () => ({ accent: 'blue', setAccent: vi.fn() }),
}))

function setup(node: React.ReactNode, path = '/') {
  vi.spyOn(ThemeContext, 'useTheme').mockReturnValue({ theme: 'dark', toggleTheme: vi.fn(), setTheme: vi.fn() })
  vi.spyOn(AuthContext, 'useAuth').mockReturnValue({
    user: null, isAuthenticated: false, isAdmin: false, logout: vi.fn(), authMode: 'none',
  } as unknown as ReturnType<typeof AuthContext.useAuth>)
  return render(
    <QueryClientProvider client={new QueryClient({ defaultOptions: { queries: { retry: false } } })}>
      <MemoryRouter initialEntries={[path]}>{node}</MemoryRouter>
    </QueryClientProvider>
  )
}

describe('TopNav', () => {
  it('is a slim bar: no page links, the logo only on a phone', () => {
    setup(<TopNav />)
    expect(screen.queryByRole('navigation')).toBeNull()
    const logo = screen.getByRole('link', { name: /GarageTracker/ })
    expect(logo.parentElement).toHaveClass('md:hidden')
  })
})

describe('SideNav', () => {
  it('puts the app tabs Map, Garage and Activity first, then Family and Garage tools', () => {
    setup(<SideNav />)
    const nav = screen.getByRole('navigation', { name: 'mainNav' })
    const hrefs = within(nav).getAllByRole('link').map((l) => l.getAttribute('href'))
    expect(hrefs.slice(0, 3)).toEqual(['/', '/garage', '/activity'])
    expect(hrefs).toContain('/garage')
    expect(within(nav).getByText('nav:groupFamily')).toBeInTheDocument()
    expect(within(nav).getByText('nav:groupGarageMore')).toBeInTheDocument()
  })

  it('shows only on a computer and marks the current page', () => {
    setup(<SideNav />, '/garage')
    expect(screen.getByRole('complementary')).toHaveClass('hidden', 'md:flex')
    const garage = screen.getAllByRole('link').find((l) => l.getAttribute('href') === '/garage')
    expect(garage).toHaveClass('bg-(--accent-soft)')
    const map = screen.getAllByRole('link').find((l) => l.getAttribute('href') === '/')
    expect(map).not.toHaveClass('bg-(--accent-soft)')
  })
})
