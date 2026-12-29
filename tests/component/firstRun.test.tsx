// @vitest-environment jsdom
import { waitFor, within } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import { finishSetup, fireEvent, openApp, screen, screenButton, useBudgetStore, useCleanApp } from './harness'

useCleanApp()

describe('first run', () => {
  it('welcomes a new person and offers a restore', async () => {
    await openApp()
    expect(await screen.findByRole('heading', { name: 'Welcome to Pocket' })).toBeInTheDocument()
    expect(screen.getByText('Restore from backup')).toBeInTheDocument()
  })

  it('explains a missing balance instead of saving nothing', async () => {
    const user = await openApp()
    await user.click(await screenButton('Start budgeting'))
    expect(await screen.findByRole('alert')).toHaveTextContent('Enter the money you have right now')
    expect(useBudgetStore.getState().status).toBe('needs-setup')
  })

  it('refuses a cycle that ends before it starts', async () => {
    const user = await openApp()
    await user.type(await screen.findByLabelText(/Money in your account right now/), '500')
    const ends = screen.getByLabelText('Cycle ends') as HTMLInputElement
    const starts = screen.getByLabelText('Cycle starts') as HTMLInputElement
    fireEvent.change(starts, { target: { value: '2026-12-20' } })
    fireEvent.change(ends, { target: { value: '2026-12-10' } })
    await user.click(await screenButton('Start budgeting'))
    expect(await screen.findByRole('alert')).toBeInTheDocument()
    expect(useBudgetStore.getState().status).toBe('needs-setup')
  })

  it('shows the daily allowance once set up', async () => {
    const user = await openApp()
    await finishSetup(user, '1000')
    expect(await screen.findByText('You can still spend today')).toBeInTheDocument()
    // RM1,000 over 30 days: RM33.33 a day (the display formats it as RM33.33).
    await waitFor(() => expect(screen.getAllByText(/33\.33/).length).toBeGreaterThan(0))
    expect(useBudgetStore.getState().snapshot!.dailyAllowance).toBe(3_333)
    expect(within(screen.getByRole('navigation')).getByText('Home')).toBeInTheDocument()
  })
})
