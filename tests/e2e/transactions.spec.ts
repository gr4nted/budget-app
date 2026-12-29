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
