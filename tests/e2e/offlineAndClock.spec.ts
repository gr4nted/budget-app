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
