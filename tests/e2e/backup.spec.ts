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
