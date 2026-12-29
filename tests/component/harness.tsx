import 'fake-indexeddb/auto'
import '@testing-library/jest-dom/vitest'
import { cleanup, fireEvent, render, screen } from '@testing-library/react'
import userEvent from '@testing-library/user-event'
import { afterEach, beforeEach } from 'vitest'
import App from '../../src/app/App'
import { getRepository } from '../../src/repositories/RepositoryFactory'
import { eraseAllData } from '../../src/services/budgetService'
import { useUiStore } from '../../src/stores/uiStore'
import { useBudgetStore } from '../../src/stores/useBudgetStore'

/**
 * Component tests drive the real app (real store, real repository) on a fake IndexedDB, the way a
 * person would: through labels, buttons and visible text. Each test starts from an empty database.
 */
export function useCleanApp() {
  beforeEach(async () => {
    await eraseAllData(getRepository(), new Date().toISOString())
    useUiStore.getState().closeForm()
    window.location.hash = '#/'
  })
  afterEach(() => cleanup())
}

export async function openApp() {
  const user = userEvent.setup()
  render(<App />)
  return user
}

/** Finish the first-run form: RM1,000 over a 30 day cycle starting today, so RM33.33 a day. */
export async function finishSetup(user: ReturnType<typeof userEvent.setup>, balance = '1000') {
  await user.type(await findBalance(), balance)
  await user.click(await screenButton('Start budgeting'))
}

export const findBalance = () => screen.findByLabelText(/Money in your account right now/)
export const screenButton = (name: string | RegExp) => screen.findByRole('button', { name })
export { fireEvent, screen, useBudgetStore }
