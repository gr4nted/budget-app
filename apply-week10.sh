#!/bin/bash
# Week 10: component tests (Testing Library) and end-to-end tests (Playwright).
# Run from the project root: bash apply-week10.sh
# It also fixes a real offline bug found by the new tests (public/sw.js).
# vitest.config.ts and public/sw.js are replaced; your old copies are kept as *.before-week10.
set -e
test -f package.json || { echo "Run this from the budget-app folder (no package.json here)."; exit 1; }
for f in vitest.config.ts public/sw.js; do
  if [ -f "$f" ] && [ ! -f "$f.before-week10" ]; then cp "$f" "$f.before-week10"; fi
done

echo "Installing test packages..."
npm i -D jsdom @testing-library/react @testing-library/user-event @testing-library/jest-dom @playwright/test @types/node

npm pkg set scripts.test="vitest run"
npm pkg set scripts.e2e="playwright test"
npm pkg set scripts.e2e:ui="playwright test --ui"
npm pkg set scripts.typecheck:e2e="tsc -p tests/e2e"
npm pkg set scripts.check="tsc -b && vitest run && npm run build && playwright test"

mkdir -p docs public tests/component tests/e2e
cat > "docs/testing.md" <<'__W10_END__'
# Testing Pocket

Three layers, each catching a different kind of mistake.

| Layer | Folder | Runs in | Catches | Command |
|---|---|---|---|---|
| Unit | `tests/unit` | Node | wrong maths in the engine, validation rules | `npm test` |
| Integration | `tests/integration` | Node + fake IndexedDB | wrong saving, loading, import and export | `npm test` |
| Regression | `tests/regression` | Node | any accidental change to the money rules (hand-checked golden month) | `npm test` |
| Component | `tests/component` | jsdom (fake browser) | forms and screens that do the wrong thing when used | `npm test` |
| End to end | `tests/e2e` | Real Chrome on the production build | things only a real browser shows: reload, offline, downloads, midnight | `npm run e2e` |

## Everyday commands

- `npm test` runs everything except end to end (about 10 seconds).
- `npm run e2e` builds the app, serves it, and drives it in Chrome. First time only: `npx playwright install chromium`.
- `npm run e2e:ui` opens Playwright's viewer, which lets you step through a test and see the page at each action.
- `npm run check` is the full gate before a release: types, tests, build, end to end.
- Coverage (optional): `npm i -D @vitest/coverage-v8`, then `npx vitest run --coverage`.

## Rules for writing tests here

- Work out the expected number by hand first, then write it into the test. Never paste in what the code printed.
- Money is always integer sen in tests, so `3_333` not `33.33`.
- Component and end-to-end tests find things the way a person would (by label, button name and visible text), not by CSS class. Renaming a class must not break a test; renaming a button should.
- The clock is always injected. Unit tests pass `todayLocal`; end-to-end tests use Playwright's `page.clock`.
- When the golden-month test fails, decide first whether the change was meant. If it was, update the numbers and the rule in `docs/financial-rules.md` in the same commit.
__W10_END__
cat > "playwright.config.ts" <<'__W10_END__'
import { defineConfig, devices } from '@playwright/test'

/**
 * End-to-end tests drive the real production build in a real browser.
 *
 *   npm run e2e            run them headless
 *   npm run e2e:ui         pick and watch tests in Playwright's UI
 *
 * First time only:  npx playwright install chromium
 * To use an already installed Chrome instead:  PW_CHROME=/path/to/chrome npm run e2e
 */
const chrome = process.env.PW_CHROME

export default defineConfig({
  testDir: 'tests/e2e',
  testMatch: '**/*.spec.ts',
  fullyParallel: true,
  forbidOnly: !!process.env.CI,
  retries: process.env.CI ? 1 : 0,
  reporter: [['list']],
  use: {
    baseURL: 'http://localhost:4173',
    // Pocket's day boundaries are Malaysian, so the browser is too.
    timezoneId: 'Asia/Kuala_Lumpur',
    viewport: { width: 390, height: 844 },
    acceptDownloads: true,
    trace: 'retain-on-failure',
    launchOptions: chrome ? { executablePath: chrome, args: ['--no-sandbox'] } : {},
  },
  projects: [{ name: 'phone', use: { ...devices['Desktop Chrome'], viewport: { width: 390, height: 844 } } }],
  // The service worker only exists in a production build, so test that and not the dev server.
  webServer: {
    command: 'npx vite build && npx vite preview --port 4173 --strictPort',
    url: 'http://localhost:4173',
    reuseExistingServer: !process.env.CI,
    timeout: 120_000,
  },
})
__W10_END__
cat > "public/sw.js" <<'__W10_END__'
// Service worker for the Pocket app. It keeps the app itself available offline.
// It never touches financial data: that lives in IndexedDB, which works offline on its own.
//
// vite.config.ts fills in VERSION and PRECACHE when the app is built, so this file is only
// useful from a build. Every file in PRECACHE is stored when the worker installs, which means
// the whole app, including lazily loaded screens, works offline after the first visit.

const VERSION = '__VERSION__'
const PRECACHE = /*__PRECACHE__*/[]

const CACHE_PREFIX = 'pocket-shell-'
// Caches from before the app was renamed. They are deleted once, so they do not linger.
const LEGACY_PREFIXES = ['budget-shell-']
const CACHE = CACHE_PREFIX + VERSION

const inScope = (path) => new URL(path, self.registration.scope).href

self.addEventListener('install', (event) => {
  // If any file fails to download, the install fails and the previous version keeps running.
  // There is no skipWaiting() here: a new version waits until the person chooses to reload,
  // so a screen is never half old code and half new.
  event.waitUntil(caches.open(CACHE).then((cache) => cache.addAll(PRECACHE.map(inScope))))
})

self.addEventListener('message', (event) => {
  if (event.data && event.data.type === 'SKIP_WAITING') self.skipWaiting()
})

self.addEventListener('activate', (event) => {
  event.waitUntil(
    (async () => {
      for (const name of await caches.keys()) {
        const ours = name.startsWith(CACHE_PREFIX) || LEGACY_PREFIXES.some((p) => name.startsWith(p))
        if (ours && name !== CACHE) await caches.delete(name)
      }
      await self.clients.claim()
    })(),
  )
})

self.addEventListener('fetch', (event) => {
  const request = event.request
  if (request.method !== 'GET') return
  if (new URL(request.url).origin !== self.location.origin) return
  event.respondWith(answer(request))
})

async function answer(request) {
  const cache = await caches.open(CACHE)
  // ignoreVary: some hosts send "Vary: Origin", and module scripts and CSS are requested with an
  // Origin header that the install-time download did not have, so a strict match would miss offline.
  const hit = await cache.match(request, { ignoreSearch: true, ignoreVary: true })
  if (hit) return hit
  // Opening the app from the home screen or a bookmark: always give the app shell.
  if (request.mode === 'navigate') {
    const shell = await cache.match(inScope('index.html'))
    if (shell) return shell
  }
  return fetch(request)
}
__W10_END__
cat > "tests/component/firstRun.test.tsx" <<'__W10_END__'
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
__W10_END__
cat > "tests/component/harness.tsx" <<'__W10_END__'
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
__W10_END__
cat > "tests/component/screens.test.tsx" <<'__W10_END__'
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
__W10_END__
cat > "tests/component/transactions.test.tsx" <<'__W10_END__'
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
__W10_END__
cat > "tests/e2e/backup.spec.ts" <<'__W10_END__'
import { readFileSync } from 'node:fs'
import { expect, test, type Page } from '@playwright/test'
import { addTransaction, setUp, watchForErrors } from './helpers'

const upload = (page: Page, name: string, text: string) =>
  page.setInputFiles('input[type=file]', { name, mimeType: 'application/json', buffer: Buffer.from(text) })

test('export, tamper, restore and erase never lose data', async ({ page }) => {
  page.on('dialog', (d) => void d.accept())
  const problems = watchForErrors(page)
  await setUp(page)
  await addTransaction(page, '12.50', 'Lunch')
  await expect(page.getByRole('dialog')).toHaveCount(0)

  // Export
  await page.goto('/#/settings')
  const [exported] = await Promise.all([page.waitForEvent('download'), page.getByText('Export backup').click()])
  expect(exported.suggestedFilename()).toMatch(/^pocket-backup-\d{4}-\d{2}-\d{2}\.json$/)
  const backup = readFileSync(await exported.path(), 'utf8')

  // Restore first saves a safety copy of what is there now
  const [safety] = await Promise.all([page.waitForEvent('download'), upload(page, 'backup.json', backup)])
  expect(safety.suggestedFilename()).toMatch(/^pocket-before-restore-/)
  await expect(page.getByText('Backup restored')).toBeVisible()

  // A tampered backup is refused and nothing downloads or changes
  const tampered = JSON.parse(backup)
  tampered.data.transactions.push({ ...tampered.data.transactions[0] })
  let extraDownload = false
  page.once('download', () => (extraDownload = true))
  await upload(page, 'tampered.json', JSON.stringify(tampered))
  await expect(page.getByText(/share the id/).first()).toBeVisible()
  expect(extraDownload).toBe(false)

  // Not JSON at all
  await upload(page, 'junk.json', 'this is not json {')
  await expect(page.getByText(/could not be read/).first()).toBeVisible()

  // Erase makes a safety copy, and the setup screen can restore it
  const [erased] = await Promise.all([page.waitForEvent('download'), page.getByText('Erase all data').click()])
  expect(erased.suggestedFilename()).toMatch(/^pocket-before-erase-/)
  await expect(page.getByRole('heading', { name: 'Welcome to Pocket' })).toBeVisible()
  await upload(page, 'safety.json', readFileSync(await erased.path(), 'utf8'))
  await expect(page.getByRole('heading', { level: 1, name: 'Settings' })).toBeVisible()

  await page.goto('/#/transactions')
  await expect(page.getByText('Lunch', { exact: true })).toBeVisible()
  expect(problems).toEqual([])
})

test('the setup screen refuses files that are not Pocket backups', async ({ page }) => {
  await page.goto('/')
  await upload(page, 'wrong.json', JSON.stringify({ hello: 'world' }))
  await expect(page.getByRole('alert')).toContainText('not a Pocket backup')
  await expect(page.getByRole('heading', { name: 'Welcome to Pocket' })).toBeVisible()
})
__W10_END__
cat > "tests/e2e/billsAndVault.spec.ts" <<'__W10_END__'
import { expect, test } from '@playwright/test'
import { setUp, watchForErrors, ymd } from './helpers'

test('a bill is set aside, then paying it leaves today\'s allowance alone', async ({ page }) => {
  page.on('dialog', (d) => void d.accept()) // "Pay now?" asks for confirmation
  const problems = watchForErrors(page)
  await setUp(page) // RM1,000, RM33.33 a day
  await page.goto('/#/bills')
  await page.getByRole('button', { name: 'New' }).click()
  const sheet = page.getByRole('dialog')
  await sheet.getByLabel('Name').fill('Rent')
  await sheet.getByLabel('Amount (RM)').fill('400')
  await sheet.getByLabel(/due date/i).fill(ymd(5))
  await sheet.getByRole('button', { name: /^Save/ }).click()
  await expect(page.getByText('RM400.00 set aside this cycle')).toBeVisible()

  await page.goto('/#/')
  await expect(page.getByText('/ RM20.00')).toBeVisible() // (1000 - 400) / 30

  await page.goto('/#/bills')
  await page.getByRole('button', { name: 'Pay', exact: true }).click()
  await expect(page.getByText('RM0.00 set aside this cycle')).toBeVisible()
  await page.goto('/#/')
  await expect(page.getByText('/ RM20.00')).toBeVisible() // paying uses money already set aside
  expect(problems).toEqual([])
})

test('a purchase can be parked for 24 hours and shows up in the Cool-Off Vault', async ({ page }) => {
  const problems = watchForErrors(page)
  await setUp(page)
  await page.goto('/#/think')
  await page.getByLabel(/What|Item|name/i).first().fill('Headphones')
  await page.getByLabel('Price (RM)').fill('250')
  await expect(page.getByText('If you buy it')).toBeVisible()
  await page.getByRole('button', { name: 'Park it for 24 hours' }).click()
  await expect(page.getByText('Cooling off')).toBeVisible()
  await expect(page.getByText('Headphones').first()).toBeVisible()

  // The money is set aside, so the daily allowance drops: (1000 - 250) / 30
  await page.goto('/#/')
  await expect(page.getByText('/ RM25.00')).toBeVisible()
  expect(problems).toEqual([])
})
__W10_END__
cat > "tests/e2e/firstRun.spec.ts" <<'__W10_END__'
import { expect, test } from '@playwright/test'
import { setUp, watchForErrors } from './helpers'

test('first run, then everything is still there after closing and reopening', async ({ page }) => {
  const problems = watchForErrors(page)
  await setUp(page, { name: 'Sam', balance: '1500' })
  await expect(page.getByText('/ RM50.00')).toBeVisible() // RM1,500 over 30 days

  await page.reload()
  await expect(page.getByText('You can still spend today')).toBeVisible()
  await expect(page.getByText('/ RM50.00')).toBeVisible()
  await expect(page.getByRole('heading', { name: 'Welcome to Pocket' })).toHaveCount(0)
  expect(problems).toEqual([])
})

test('a missing balance is explained, not ignored', async ({ page }) => {
  await page.goto('/')
  await page.getByRole('button', { name: 'Start budgeting' }).click()
  await expect(page.getByRole('alert')).toContainText('Enter the money you have right now')
})

test('the page is titled Pocket', async ({ page }) => {
  await page.goto('/')
  await expect(page).toHaveTitle('Pocket')
})
__W10_END__
cat > "tests/e2e/helpers.ts" <<'__W10_END__'
import { expect, type Page } from '@playwright/test'

const fmt = new Intl.DateTimeFormat('en-US', { timeZone: 'Asia/Kuala_Lumpur', year: 'numeric', month: '2-digit', day: '2-digit' })

/** A Kuala Lumpur date as YYYY-MM-DD, `offsetDays` from now. */
export function ymd(offsetDays = 0, from = Date.now()): string {
  const p = Object.fromEntries(fmt.formatToParts(new Date(from + offsetDays * 86_400_000)).map((x) => [x.type, x.value]))
  return `${p.year}-${p.month}-${p.day}`
}

/** Fail the test on any uncaught error or console error, so silent breakage cannot pass. */
export function watchForErrors(page: Page): string[] {
  const problems: string[] = []
  page.on('console', (m) => m.type() === 'error' && problems.push(`console: ${m.text()}`))
  page.on('pageerror', (e) => problems.push(`pageerror: ${e.message}`))
  return problems
}

/** First run: RM1,000 over a 30 day cycle starting today unless told otherwise. */
export async function setUp(page: Page, opts: { balance?: string; name?: string; start?: string; end?: string } = {}) {
  await page.goto('/')
  await expect(page.getByRole('heading', { name: 'Welcome to Pocket' })).toBeVisible()
  if (opts.name) await page.getByLabel('Your name (optional)').fill(opts.name)
  await page.getByLabel(/Money in your account right now/).fill(opts.balance ?? '1000')
  if (opts.start) await page.getByLabel('Cycle starts').fill(opts.start)
  if (opts.end) await page.getByLabel('Cycle ends').fill(opts.end)
  await page.getByRole('button', { name: 'Start budgeting' }).click()
  await expect(page.getByText('You can still spend today')).toBeVisible()
}

/** Opens the add sheet, fills it in and presses Save. Returns the dialog. */
export async function addTransaction(page: Page, amount: string, description: string, date?: string) {
  await page.getByRole('navigation').getByRole('button', { name: /Add/ }).click()
  const dialog = page.getByRole('dialog', { name: 'Add transaction' })
  await dialog.getByLabel('Amount (RM)').fill(amount)
  if (date) await dialog.getByLabel('Date').fill(date)
  await dialog.getByLabel('Description (optional)').fill(description)
  await dialog.getByRole('button', { name: 'Save', exact: true }).click()
  return dialog
}
__W10_END__
cat > "tests/e2e/offlineAndClock.spec.ts" <<'__W10_END__'
import { expect, test } from '@playwright/test'
import { addTransaction, setUp, watchForErrors } from './helpers'

test('after the first visit the app opens and works with no connection', async ({ page, context }) => {
  const problems = watchForErrors(page)
  await setUp(page)
  // The service worker takes over after its first install. Wait for it, then reload so it controls the page.
  await page.evaluate(async () => { await navigator.serviceWorker.ready })
  await page.reload()
  await expect.poll(() => page.evaluate(() => navigator.serviceWorker.controller !== null)).toBe(true)

  await context.setOffline(true)
  await page.reload()
  await expect(page.getByText('You can still spend today')).toBeVisible()
  await expect(page.getByText(/You are offline/)).toBeVisible()

  await addTransaction(page, '8', 'Teh tarik')
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await expect(page.getByText('RM8.00 spent')).toBeVisible()

  await context.setOffline(false)
  await page.reload()
  await expect(page.getByText('RM8.00 spent')).toBeVisible()
  expect(problems.filter((p) => !/Failed to load resource|net::ERR/.test(p))).toEqual([])
})

test('crossing midnight in Kuala Lumpur starts a new day with a new allowance', async ({ page }) => {
  // 23:30 on 21 Dec 2026 in Kuala Lumpur is 15:30 UTC.
  await page.clock.install({ time: new Date('2026-12-21T15:30:00.000Z') })
  await setUp(page, { start: '2026-12-21', end: '2027-01-19' })
  await expect(page.getByText('/ RM33.33')).toBeVisible() // RM1,000 over 30 days

  await addTransaction(page, '10', 'Late snack')
  await expect(page.getByText('RM10.00 spent')).toBeVisible()

  // Half an hour later it is the 22nd. Returning to the tab recalculates the day.
  await page.clock.setSystemTime(new Date('2026-12-21T16:05:00.000Z'))
  await page.evaluate(() => document.dispatchEvent(new Event('visibilitychange')))
  // RM990 left over 29 days: RM34.13, and nothing spent yet today.
  await expect(page.getByText('/ RM34.13')).toBeVisible()
  await expect(page.getByText('RM0.00 spent')).toBeVisible()
})
__W10_END__
cat > "tests/e2e/transactions.spec.ts" <<'__W10_END__'
import { expect, test } from '@playwright/test'
import { addTransaction, setUp, watchForErrors, ymd } from './helpers'

test('spending lowers what is left today and survives a reload', async ({ page }) => {
  const problems = watchForErrors(page)
  await setUp(page)
  await addTransaction(page, '12.50', 'Lunch')
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await expect(page.getByText('RM12.50 spent')).toBeVisible()

  await page.reload()
  await expect(page.getByText('RM12.50 spent')).toBeVisible()
  await page.goto('/#/transactions')
  await expect(page.getByText('Lunch', { exact: true })).toBeVisible()
  expect(problems).toEqual([])
})

test('a likely duplicate asks once; you can go back or save anyway', async ({ page }) => {
  await setUp(page)
  await addTransaction(page, '12.50', 'Lunch')
  await expect(page.getByRole('dialog')).toHaveCount(0)

  await addTransaction(page, '12.50', 'lunch ')
  await expect(page.getByText('Double-check this')).toBeVisible()
  await page.getByRole('button', { name: 'Go back and edit' }).click()
  await expect(page.getByText('Double-check this')).toHaveCount(0)

  await page.getByRole('dialog').getByRole('button', { name: 'Save', exact: true }).click()
  await page.getByRole('button', { name: 'Save anyway' }).click()
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await page.goto('/#/transactions')
  await expect(page.getByText(/^lunch$/i)).toHaveCount(2)
})

test('date typos are caught: far future asks, out of range is refused', async ({ page }) => {
  await setUp(page)
  await addTransaction(page, '5', 'Typo year', '2062-12-21')
  await expect(page.getByText(/more than a year away/)).toBeVisible()
  await page.getByRole('button', { name: 'Go back and edit' }).click()

  await page.getByRole('dialog').getByLabel('Date').fill('2101-01-01')
  await page.getByRole('dialog').getByRole('button', { name: 'Save', exact: true }).click()
  await expect(page.getByRole('alert').first()).toContainText('between 2000 and 2100')
  await page.getByRole('button', { name: 'Cancel' }).click()
  await page.goto('/#/transactions')
  await expect(page.getByText('Typo year')).toHaveCount(0)
})

test('an expense dated in the future does not change today', async ({ page }) => {
  await setUp(page)
  await addTransaction(page, '40', 'Concert', ymd(3))
  await expect(page.getByRole('dialog')).toHaveCount(0)
  await expect(page.getByText('RM0.00 spent')).toBeVisible()
})
__W10_END__
cat > "tests/e2e/tsconfig.json" <<'__W10_END__'
{
  "compilerOptions": {
    "target": "ES2022",
    "lib": ["ES2022", "DOM"],
    "module": "ESNext",
    "moduleResolution": "bundler",
    "strict": true,
    "noEmit": true,
    "skipLibCheck": true,
    "types": ["node"],
    "verbatimModuleSyntax": true,
    "erasableSyntaxOnly": true
  },
  "include": ["."]
}
__W10_END__
cat > "vitest.config.ts" <<'__W10_END__'
import { defineConfig } from 'vitest/config'

// Unit and integration tests run in plain Node. Component tests opt in to a fake browser with
// `// @vitest-environment jsdom` on their first line. End-to-end tests (tests/e2e) belong to
// Playwright and are deliberately not matched here.
export default defineConfig({
  test: { environment: 'node', include: ['tests/**/*.test.{ts,tsx}'] },
})
__W10_END__

touch .gitignore
for line in test-results playwright-report; do grep -qx "$line" .gitignore || echo "$line" >> .gitignore; done

echo
echo "Done. Next:"
echo "  npx playwright install chromium     (once; downloads the test browser)"
echo "  npm test                            (unit, integration, component)"
echo "  npm run e2e                         (end to end, builds the app first)"