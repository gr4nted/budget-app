// @vitest-environment jsdom
import { waitFor, within } from '@testing-library/react'
import { describe, expect, it } from 'vitest'
import { finishSetup, openApp, screen, useBudgetStore, useCleanApp } from './harness'

useCleanApp()

async function readyApp() {
  const user = await openApp()
  await finishSetup(user, '1000')
  await screen.findByText('You can still spend today')
  return user
}

async function openForm(user: Awaited<ReturnType<typeof openApp>>) {
  await user.click(within(screen.getByRole('navigation')).getByRole('button', { name: /Add/ }))
  return screen.findByRole('dialog', { name: 'Add transaction' })
}

async function fill(user: Awaited<ReturnType<typeof openApp>>, amount: string, description: string) {
  await user.type(screen.getByLabelText('Amount (RM)'), amount)
  await user.type(screen.getByLabelText('Description (optional)'), description)
}

const saveButton = () => screen.getByRole('button', { name: 'Save' })
const transactions = () => useBudgetStore.getState().state!.transactions

describe('adding a transaction', () => {
  it('asks for an amount instead of saving zero', async () => {
    const user = await readyApp()
    await openForm(user)
    await user.click(saveButton())
    expect(await screen.findByRole('alert')).toHaveTextContent('Enter an amount greater than zero')
    expect(transactions()).toHaveLength(0)
  })

  it('refuses a ridiculous amount with the limit in plain words', async () => {
    const user = await readyApp()
    await openForm(user)
    await fill(user, '99999999', 'Yacht')
    await user.click(saveButton())
    expect(await screen.findByRole('alert')).toBeInTheDocument()
    expect(transactions()).toHaveLength(0)
  })

  it('saves a normal expense, closes the form and lowers what is left today', async () => {
    const user = await readyApp()
    await openForm(user)
    await fill(user, '12.50', 'Lunch')
    await user.click(saveButton())
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument())
    expect(transactions().map((t) => [t.amount, t.description])).toEqual([[1_250, 'Lunch']])
    expect(useBudgetStore.getState().snapshot!.remainingToday).toBe(3_333 - 1_250)
  })

  it('Escape and Cancel close the form without saving', async () => {
    const user = await readyApp()
    await openForm(user)
    await user.type(screen.getByLabelText('Amount (RM)'), '5')
    await user.keyboard('{Escape}')
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument())
    await openForm(user)
    await user.click(screen.getByRole('button', { name: 'Cancel' }))
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument())
    expect(transactions()).toHaveLength(0)
  })

  it('switching to Income changes the category choices', async () => {
    const user = await readyApp()
    await openForm(user)
    const category = screen.getByLabelText('Category') as HTMLSelectElement
    const expenseOptions = [...category.options].map((o) => o.value)
    await user.click(screen.getByRole('button', { name: 'Income' }))
    const incomeOptions = [...(screen.getByLabelText('Category') as HTMLSelectElement).options].map((o) => o.value)
    expect(incomeOptions).not.toEqual(expenseOptions)
    expect(screen.getByRole('button', { name: 'Income' })).toHaveAttribute('aria-pressed', 'true')
  })
})

describe('the double-check panel', () => {
  async function saveLunch(user: Awaited<ReturnType<typeof openApp>>) {
    await openForm(user)
    await fill(user, '12.50', 'Lunch')
    await user.click(saveButton())
  }

  it('warns about a likely duplicate, lets you go back, or save anyway', async () => {
    const user = await readyApp()
    await saveLunch(user)
    await waitFor(() => expect(transactions()).toHaveLength(1))
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument())

    await saveLunch(user)
    const panel = await screen.findByText('Double-check this')
    expect(panel).toBeInTheDocument()
    expect(transactions()).toHaveLength(1) // nothing saved while it waits for you

    await user.click(screen.getByRole('button', { name: 'Go back and edit' }))
    expect(screen.queryByText('Double-check this')).not.toBeInTheDocument()
    expect(screen.getByLabelText('Amount (RM)')).toHaveValue('12.50')

    await user.click(saveButton())
    await screen.findByText('Double-check this')
    await user.click(screen.getByRole('button', { name: 'Save anyway' }))
    await waitFor(() => expect(transactions()).toHaveLength(2))
  })

  it('stays quiet for a different amount', async () => {
    const user = await readyApp()
    await saveLunch(user)
    await waitFor(() => expect(screen.queryByRole('dialog')).not.toBeInTheDocument())
    await openForm(user)
    await fill(user, '9.90', 'Lunch')
    await user.click(saveButton())
    await waitFor(() => expect(transactions()).toHaveLength(2))
    expect(screen.queryByText('Double-check this')).not.toBeInTheDocument()
  })
})
