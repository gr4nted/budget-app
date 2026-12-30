import { expect, test, type Page } from '@playwright/test'
import { MockSupabase } from './mockSupabase'
import { addTransaction, setUp, watchForErrors } from './helpers'

/**
 * Two browsers (a phone and a laptop) share one pretend cloud. The real app, with the real
 * Supabase library, runs in both. Only Supabase's servers are replaced.
 */
async function signIn(page: Page, email: string, password: string, create = false) {
  await page.goto('/#/settings')
  if (create) await page.getByRole('button', { name: 'Create an account' }).click()
  await page.getByLabel('Email').fill(email)
  await page.getByLabel(/^Password/).fill(password)
  await page.getByRole('button', { name: create ? 'Create account' : 'Sign in' }).click()
  await expect(page.getByText(`Signed in as`)).toBeVisible()
}

test('a budget made on the phone shows up on the laptop, and edits travel both ways', async ({ browser }) => {
  const cloud = new MockSupabase()
  const phone = await browser.newContext()
  const laptop = await browser.newContext()
  await cloud.attach(phone)
  await cloud.attach(laptop)
  const p = await phone.newPage()
  const l = await laptop.newPage()
  const problems = [...watchForErrors(p), ...watchForErrors(l)]

  // Phone: set up, spend, then turn on sync.
  await setUp(p, { name: 'Sam' })
  await addTransaction(p, '12.50', 'Lunch')
  await expect(p.getByRole('dialog')).toHaveCount(0)
  await signIn(p, 'sam@example.com', 'correct horse', true)
  await expect(p.getByText(/Up to date/)).toBeVisible()

  // Laptop: a brand new device signs in from the setup screen and the budget arrives by itself.
  await l.goto('/')
  await expect(l.getByRole('heading', { name: 'Welcome to Pocket' })).toBeVisible()
  await l.getByLabel('Email').fill('sam@example.com')
  await l.getByLabel(/^Password/).fill('correct horse')
  await l.getByRole('button', { name: 'Sign in' }).click()
  await expect(l.getByText('You can still spend today')).toBeVisible({ timeout: 15_000 })
  await expect(l.getByText('RM12.50 spent')).toBeVisible()

  // Laptop edits; phone picks it up with "Sync now".
  await addTransaction(l, '8', 'Teh tarik')
  await expect(l.getByRole('dialog')).toHaveCount(0)
  await l.goto('/#/settings')
  await expect(l.getByText(/Up to date/)).toBeVisible({ timeout: 15_000 })
  await expect.poll(() => [...(cloud.rows.get('user-1')?.values() ?? [])].filter((r) => r.kind === 'transactions' && !r.deleted).length, { timeout: 15_000 }).toBe(2)
  await p.goto('/#/settings')
  await p.getByRole('button', { name: 'Sync now' }).click()
  await p.goto('/#/')
  await expect(p.getByText('RM20.50 spent')).toBeVisible({ timeout: 15_000 })

  // Delete on the phone, and it disappears from the laptop.
  await p.goto('/#/transactions')
  await p.getByText('Lunch', { exact: true }).click()
  p.once('dialog', (d) => void d.accept())
  await p.getByRole('button', { name: 'Delete' }).click()
  await p.goto('/#/settings')
  await expect(p.getByText(/Up to date/)).toBeVisible({ timeout: 15_000 })
  await expect.poll(() => [...(cloud.rows.get('user-1')?.values() ?? [])].some((r) => r.kind === 'transactions' && r.deleted), { timeout: 15_000 }).toBe(true)
  await l.goto('/#/settings')
  await l.getByRole('button', { name: 'Sync now' }).click()
  await l.goto('/#/transactions')
  await expect(l.getByText('Lunch', { exact: true })).toHaveCount(0, { timeout: 15_000 })
  await expect(l.getByText('Teh tarik')).toBeVisible()

  // Nothing but the cloud address was contacted, and the page raised no errors.
  expect(problems.filter((m) => !/Failed to load resource/.test(m))).toEqual([])
  await phone.close()
  await laptop.close()
})

test('a wrong password is explained in plain words', async ({ page, context }) => {
  const cloud = new MockSupabase()
  await cloud.attach(context)
  await setUp(page)
  await page.goto('/#/settings')
  await page.getByLabel('Email').fill('nobody@example.com')
  await page.getByLabel(/^Password/).fill('whatever123')
  await page.getByRole('button', { name: 'Sign in' }).click()
  await expect(page.getByRole('alert')).toContainText('do not match')
})

test('two separate budgets are not merged: the second device is asked first', async ({ browser }) => {
  const cloud = new MockSupabase()
  const a = await browser.newContext(); const b = await browser.newContext()
  await cloud.attach(a); await cloud.attach(b)
  const pa = await a.newPage(); const pb = await b.newPage()
  await setUp(pa, { balance: '1000' })
  await signIn(pa, 'sam@example.com', 'correct horse', true)
  await expect(pa.getByText(/Up to date/)).toBeVisible()

  await setUp(pb, { balance: '50' })
  await signIn(pb, 'sam@example.com', 'correct horse')
  await expect(pb.getByText('This account already has a budget')).toBeVisible({ timeout: 15_000 })
  await pb.goto('/#/')
  await expect(pb.getByText('/ RM1.66')).toBeVisible() // still its own RM50 budget over 30 days
  pb.on('dialog', (d) => void d.accept())
  await pb.goto('/#/settings')
  const [safety] = await Promise.all([pb.waitForEvent('download'), pb.getByRole('button', { name: 'Use the cloud copy on this device' }).click()])
  expect(safety.suggestedFilename()).toMatch(/^pocket-before-cloud-copy/)
  await pb.goto('/#/')
  await expect(pb.getByText('/ RM33.33')).toBeVisible({ timeout: 15_000 })
  await a.close(); await b.close()
})
