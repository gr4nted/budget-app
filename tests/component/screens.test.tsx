// @vitest-environment jsdom
import { waitFor } from '@testing-library/react'
import { beforeAll, describe, expect, it, vi } from 'vitest'
import { finishSetup, openApp, screen, useCleanApp } from './harness'

useCleanApp()

// Charts measure their container. jsdom has no layout, so give it a do-nothing observer.
beforeAll(() => {
  vi.stubGlobal('ResizeObserver', class { observe() {} unobserve() {} disconnect() {} })
})

const SCREENS = [
  ['transactions', 'Activity'],
  ['budgets', 'Budgets'],
  ['goals', 'Savings goals'],
  ['bills', 'Bills'],
  ['cycle', 'Pay cycle'],
  ['health', 'Financial health'],
  ['forecast', 'Forecast'],
  ['insights', 'Insights'],
  ['think', 'Think first'],
  ['settings', 'Settings'],
  ['analytics', 'Analytics'],
] as const

describe('every screen opens on a brand new budget without crashing', () => {
  it.each(SCREENS)('/%s', async (path, heading) => {
    const user = await openApp()
    await finishSetup(user)
    await screen.findByText('You can still spend today')
    window.location.hash = `#/${path}`
    expect(await screen.findByRole('heading', { level: 1, name: heading }, { timeout: 3000 })).toBeInTheDocument()
    expect(screen.queryByText('Something went wrong')).not.toBeInTheDocument()
  })

  it('an unknown address goes back home', async () => {
    const user = await openApp()
    await finishSetup(user)
    await screen.findByText('You can still spend today')
    window.location.hash = '#/nowhere'
    await waitFor(() => expect(window.location.hash).toBe('#/'))
    expect(await screen.findByText('You can still spend today')).toBeInTheDocument()
  })
})
