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
