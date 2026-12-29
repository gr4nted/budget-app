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
