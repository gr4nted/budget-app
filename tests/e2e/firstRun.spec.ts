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
