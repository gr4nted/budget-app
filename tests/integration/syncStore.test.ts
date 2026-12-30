import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { createSyncStore } from '../../src/sync/syncStore'
import type { Transaction } from '../../src/types'
import { MemoryRemote } from '../support/memoryRemote'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []
afterEach(async () => {
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

const account = { id: 'a1', name: 'Main', openingBalance: 100_000, createdAt: NOW }
const spend = (id: string, amount: number): Transaction => tx({ id, type: 'expense', amount, date: '2026-12-21' })

function app(cloud: MemoryRemote, opts: { online?: boolean } = {}) {
  const name = `store-${++counter}`
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  const repo = new LocalBudgetRepository(db)
  const env = { online: opts.online ?? true, refreshed: 0, safetyCopies: 0, minutes: 0 }
  const store = createSyncStore({
    getDb: () => db,
    makeRemote: async () => cloud,
    now: () => new Date(Date.parse('2026-12-21T04:00:00.000Z') + env.minutes * 60_000),
    online: () => env.online,
    refresh: async () => { env.refreshed++ },
    saveSafetyCopy: async () => { env.safetyCopies++ },
    debounceMs: 0,
  })
  return { db, repo, env, store }
}
const transactionIds = async (a: ReturnType<typeof app>) => (await a.repo.getTransactions()).map((t) => `${t.id}:${t.amount}`).sort()

describe('the sync controller', () => {
  it('starts, uploads a new budget and reports it is up to date', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 100))
    expect(a.store.getState().status).toBe('off')
    await a.store.getState().start('u1')
    expect(a.store.getState()).toMatchObject({ status: 'idle', pending: 0, error: null })
    expect(a.store.getState().lastSyncedAt).not.toBeNull()
    expect(cloud.rows.size).toBe(2)
    expect(a.env.refreshed).toBe(0) // nothing came down, so the screen is not reloaded
  })

  it('a new device downloads everything and refreshes the screen', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud); const b = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 100))
    await a.store.getState().start('u1')
    await b.store.getState().start('u1')
    expect(await transactionIds(b)).toEqual(['t1:100'])
    expect(b.env.refreshed).toBe(1)
  })

  it('edits made while signed out are timed when they happen, so they lose to a later edit elsewhere', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud); const b = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 100))
    await a.store.getState().start('u1')
    await b.store.getState().start('u1')

    a.store.getState().stop() // signed out on the phone
    a.env.minutes = 10
    await a.repo.saveTransaction(spend('t1', 111)) // edited at minute 10, signed out
    a.store.getState().noteLocalChange()
    await vi.waitFor(async () => expect((await a.db.syncMeta.get('transactions/t1'))?.dirty).toBe(1))

    b.env.minutes = 20
    await b.repo.saveTransaction(spend('t1', 222)) // edited at minute 20 on the laptop
    b.store.getState().noteLocalChange()
    await vi.waitFor(() => expect(cloud.rows.get('transactions/t1')!.data).toMatchObject({ amount: 222 }))

    a.env.minutes = 60 // phone signs in much later
    await a.store.getState().start('u1')
    expect(await transactionIds(a)).toEqual(['t1:222']) // the later edit wins, not the later sync
  })

  it('offline: changes are noticed and kept, and go up when the connection returns', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.store.getState().start('u1')
    a.env.online = false
    await a.repo.saveTransaction(spend('t1', 100))
    a.store.getState().noteLocalChange()
    await vi.waitFor(() => expect(a.store.getState()).toMatchObject({ status: 'offline', pending: 1 }))
    expect(cloud.rows.has('transactions/t1')).toBe(false)

    a.env.online = true
    await a.store.getState().syncNow()
    expect(a.store.getState()).toMatchObject({ status: 'idle', pending: 0 })
    expect(cloud.rows.has('transactions/t1')).toBe(true)
  })

  it('a lost connection mid-sync shows as offline, a server problem as an error, and both recover', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.store.getState().start('u1')

    cloud.offline = true
    await a.store.getState().syncNow()
    expect(a.store.getState()).toMatchObject({ status: 'offline', error: null })

    cloud.offline = false
    cloud.pull = async () => { throw new Error('permission denied for table records') }
    await a.store.getState().syncNow()
    expect(a.store.getState().status).toBe('error')
    expect(a.store.getState().error).toMatch(/safe on this device/)
    expect(a.store.getState().error).not.toMatch(/permission denied/) // no database details on screen

    delete (cloud as unknown as { pull?: unknown }).pull
    await a.store.getState().syncNow()
    expect(a.store.getState().status).toBe('idle')
  })

  it('does not run two rounds at once', async () => {
    const cloud = new MemoryRemote()
    const a = app(cloud)
    await a.repo.saveAccount(account)
    await a.store.getState().start('u1')
    const before = cloud.pulls
    await Promise.all([a.store.getState().syncNow(), a.store.getState().syncNow(), a.store.getState().syncNow()])
    // One running round, plus one follow-up for the requests that arrived meanwhile.
    expect(cloud.pulls - before).toBeLessThanOrEqual(2)
  })
})

describe('when this device and the cloud both already have a budget', () => {
  async function both() {
    const cloud = new MemoryRemote()
    const a = app(cloud); const b = app(cloud)
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('cloud-1', 100))
    await a.store.getState().start('u1')
    await b.repo.saveAccount({ ...account, openingBalance: 5 })
    await b.repo.saveTransaction(spend('mine', 999))
    await b.store.getState().start('u1')
    return { cloud, a, b }
  }

  it('waits for the person and changes nothing', async () => {
    const { cloud, b } = await both()
    expect(b.store.getState().status).toBe('choose')
    expect(await transactionIds(b)).toEqual(['mine:999'])
    expect(cloud.rows.has('transactions/mine')).toBe(false)
    await b.repo.saveTransaction(spend('another', 1))
    b.store.getState().noteLocalChange()
    await new Promise((r) => setTimeout(r, 30))
    expect(cloud.rows.has('transactions/another')).toBe(false) // still nothing uploaded
    expect(b.store.getState().status).toBe('choose')
  })

  it('choosing the cloud copy saves a backup first, then replaces this device\'s budget', async () => {
    const { b } = await both()
    await b.store.getState().useCloudCopy()
    expect(b.env.safetyCopies).toBe(1)
    expect(await transactionIds(b)).toEqual(['cloud-1:100'])
    expect(b.store.getState().status).toBe('idle')
    expect(b.env.refreshed).toBe(1)
  })

  it('if the cloud copy cannot be downloaded, nothing here is lost and the choice stays open', async () => {
    const { cloud, b } = await both()
    cloud.offline = true
    await b.store.getState().useCloudCopy()
    expect(b.store.getState().status).toBe('choose')
    expect(b.store.getState().error).toMatch(/No connection/)
    expect(await transactionIds(b)).toEqual(['mine:999'])
  })

  it('if the connection drops during the download, the next round finishes it', async () => {
    const { cloud, b } = await both()
    const realPull = cloud.pull.bind(cloud)
    cloud.pull = async () => { throw new TypeError('Failed to fetch') }
    await b.store.getState().useCloudCopy()
    expect(b.env.safetyCopies).toBe(1)
    expect(b.store.getState().status).toBe('offline')
    cloud.pull = realPull
    await b.store.getState().syncNow()
    expect(b.store.getState().status).toBe('idle')
    expect(await transactionIds(b)).toEqual(['cloud-1:100'])
  })
})
