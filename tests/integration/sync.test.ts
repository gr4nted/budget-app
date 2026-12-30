import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import {
  connectTo, countPending, detectLocalChanges, discardLocalData, getDeviceId, planConnection, syncOnce,
} from '../../src/sync/engine'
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

/** One device: its own database, and its own clock. */
function device(label: string) {
  const name = `sync-${label}-${++counter}`
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  const repo = new LocalBudgetRepository(db)
  const clock = { t: Date.parse('2026-12-21T04:00:00.000Z') }
  const at = (minutes: number) => new Date(Date.parse('2026-12-21T04:00:00.000Z') + minutes * 60_000).toISOString()
  return { label, db, repo, clock, at }
}
type Device = ReturnType<typeof device>

const USER = 'user-1'
const account = { id: 'a1', name: 'Main', openingBalance: 100_000, createdAt: NOW }
const spend = (id: string, amount: number, over: Partial<Transaction> = {}): Transaction =>
  tx({ id, type: 'expense', amount, date: '2026-12-21', ...over })

/** Connects (as the app would) and runs a round at the given time. */
async function sync(d: Device, remote: MemoryRemote, minutes: number) {
  const plan = await planConnection(d.db, remote, USER)
  expect(plan).not.toBe('choose')
  return syncOnce(d.db, remote, d.at(minutes))
}
const amounts = async (d: Device) => (await d.repo.getTransactions()).map((t) => `${t.id}:${t.amount}`).sort()

describe('first connection', () => {
  it('sends this device\'s budget to an empty cloud, and a fresh device downloads it', async () => {
    const cloud = new MemoryRemote()
    const phone = device('phone')
    await phone.repo.saveAccount(account)
    await phone.repo.saveTransaction(spend('t1', 1_250))
    expect(await planConnection(phone.db, cloud, USER)).toBe('upload')
    const first = await syncOnce(phone.db, cloud, phone.at(1))
    expect(first.pushed).toBe(2)

    const laptop = device('laptop')
    expect(await planConnection(laptop.db, cloud, USER)).toBe('download')
    const second = await syncOnce(laptop.db, cloud, laptop.at(2))
    expect(second.applied).toBe(2)
    expect(await laptop.repo.getAccounts()).toEqual([account])
    expect(await amounts(laptop)).toEqual(['t1:1250'])
  })

  it('does not merge two separate budgets: the person has to choose', async () => {
    const cloud = new MemoryRemote()
    const a = device('a'); const b = device('b')
    await a.repo.saveAccount(account)
    await planConnection(a.db, cloud, USER)
    await syncOnce(a.db, cloud, a.at(1))
    await b.repo.saveAccount({ ...account, openingBalance: 5 })
    expect(await planConnection(b.db, cloud, USER)).toBe('choose')
    // Nothing was touched while waiting for the choice.
    expect((await b.repo.getAccounts())[0].openingBalance).toBe(5)
    expect(await countPending(b.db)).toBe(0)
  })

  it('choosing the cloud copy replaces this device\'s data with it', async () => {
    const cloud = new MemoryRemote()
    const a = device('a'); const b = device('b')
    await a.repo.saveAccount(account)
    await a.repo.saveTransaction(spend('t1', 500))
    await planConnection(a.db, cloud, USER)
    await syncOnce(a.db, cloud, a.at(1))
    await b.repo.saveAccount({ ...account, openingBalance: 5 })
    await b.repo.saveTransaction(spend('local-only', 999))
    await discardLocalData(b.db)
    await connectTo(b.db, USER)
    await syncOnce(b.db, cloud, b.at(2))
    expect(await amounts(b)).toEqual(['t1:500'])
    expect((await b.repo.getAccounts())[0].openingBalance).toBe(100_000)
    expect(cloud.rows.has('transactions/local-only')).toBe(false)
  })

  it('a different person signing in on the same device starts clean and is asked, not mixed in', async () => {
    const cloud = new MemoryRemote()
    const a = device('a')
    await a.repo.saveAccount(account)
    await planConnection(a.db, cloud, 'user-1')
    await syncOnce(a.db, cloud, a.at(1))
    const other = new MemoryRemote() // user-2's cloud is empty
    expect(await planConnection(a.db, other, 'user-2')).toBe('upload')
    const result = await syncOnce(a.db, other, a.at(2))
    expect(result.pushed).toBe(1)
    expect(other.rows.size).toBe(1)
  })
})

describe('keeping devices in step', () => {
  async function pair() {
    const cloud = new MemoryRemote()
    const phone = device('phone'); const laptop = device('laptop')
    await phone.repo.saveAccount(account)
    await phone.repo.saveTransaction(spend('t1', 1_000))
    await sync(phone, cloud, 1)
    await sync(laptop, cloud, 2)
    return { cloud, phone, laptop }
  }

  it('an edit, an addition and a deletion all arrive', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.saveTransaction(spend('t1', 2_000)) // edit
    await phone.repo.saveTransaction(spend('t2', 300)) // addition
    await sync(phone, cloud, 3)
    await sync(laptop, cloud, 4)
    expect(await amounts(laptop)).toEqual(['t1:2000', 't2:300'])

    await laptop.repo.deleteTransaction('t1')
    await sync(laptop, cloud, 5)
    await sync(phone, cloud, 6)
    expect(await amounts(phone)).toEqual(['t2:300'])
    expect(cloud.rows.get('transactions/t1')!.deleted).toBe(true) // kept as a tombstone
  })

  it('a second round with nothing new changes nothing and sends nothing', async () => {
    const { cloud, phone } = await pair()
    const again = await syncOnce(phone.db, cloud, phone.at(10))
    expect(again).toEqual({ applied: 0, skipped: 0, keptLocal: 0, pushed: 0 })
  })

  it('a conflict goes to the newest edit, whichever device syncs first', async () => {
    for (const phoneFirst of [true, false]) {
      const { cloud, phone, laptop } = await pair()
      await phone.repo.saveTransaction(spend('t1', 1_111)) // edited at minute 10
      phone.clock.t = 0
      await detectLocalChanges(phone.db, await getDeviceId(phone.db), phone.at(10))
      await laptop.repo.saveTransaction(spend('t1', 2_222)) // edited later, at minute 20
      await detectLocalChanges(laptop.db, await getDeviceId(laptop.db), laptop.at(20))
      if (phoneFirst) { await sync(phone, cloud, 30); await sync(laptop, cloud, 31); await sync(phone, cloud, 32) }
      else { await sync(laptop, cloud, 30); await sync(phone, cloud, 31); await sync(laptop, cloud, 32) }
      expect(await amounts(phone)).toEqual(['t1:2222'])
      expect(await amounts(laptop)).toEqual(['t1:2222'])
    }
  })

  it('an exact tie in time gives both devices the same winner', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.saveTransaction(spend('t1', 111))
    await laptop.repo.saveTransaction(spend('t1', 222))
    await detectLocalChanges(phone.db, await getDeviceId(phone.db), phone.at(10))
    await detectLocalChanges(laptop.db, await getDeviceId(laptop.db), phone.at(10)) // same minute
    await sync(phone, cloud, 30); await sync(laptop, cloud, 31); await sync(phone, cloud, 32)
    expect(await amounts(phone)).toEqual(await amounts(laptop))
  })

  it('a deletion beats an older edit, but a newer edit brings the record back', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.deleteTransaction('t1')
    await detectLocalChanges(phone.db, await getDeviceId(phone.db), phone.at(10))
    await laptop.repo.saveTransaction(spend('t1', 7_000))
    await detectLocalChanges(laptop.db, await getDeviceId(laptop.db), phone.at(5)) // older than the delete
    await sync(phone, cloud, 20); await sync(laptop, cloud, 21)
    expect(await amounts(laptop)).toEqual([])

    await laptop.repo.saveTransaction(spend('t1', 8_000)) // a newer edit after the delete
    await sync(laptop, cloud, 40); await sync(phone, cloud, 41)
    expect(await amounts(phone)).toEqual(['t1:8000'])
  })

  it('days offline: every change made meanwhile is sent when the connection is back', async () => {
    const { cloud, phone, laptop } = await pair()
    cloud.offline = true
    await phone.repo.saveTransaction(spend('o1', 100))
    await expect(syncOnce(phone.db, cloud, phone.at(60))).rejects.toThrow('Failed to fetch')
    await phone.repo.saveTransaction(spend('o2', 200))
    await expect(syncOnce(phone.db, cloud, phone.at(60 * 24))).rejects.toThrow()
    expect(await countPending(phone.db)).toBeGreaterThanOrEqual(1)
    cloud.offline = false
    await sync(phone, cloud, 60 * 48)
    await sync(laptop, cloud, 60 * 48 + 1)
    expect(await amounts(laptop)).toEqual(['o1:100', 'o2:200', 't1:1000'])
    expect(await countPending(phone.db)).toBe(0)
  })

  it('restoring a backup counts as editing everything and deleting what the backup lacks', async () => {
    const { cloud, phone, laptop } = await pair()
    await phone.repo.saveTransaction(spend('t2', 50))
    await sync(phone, cloud, 3); await sync(laptop, cloud, 4)
    const backup = await phone.repo.exportBackup(phone.at(5))
    backup.data.transactions = backup.data.transactions.filter((t) => t.id === 't1') // t2 is not in it
    await phone.repo.importBackup(backup)
    await sync(phone, cloud, 6); await sync(laptop, cloud, 7)
    expect(await amounts(laptop)).toEqual(['t1:1000'])
  })

  it('erasing all data on one device erases it on the others too', async () => {
    const { cloud, phone, laptop } = await pair()
    await eraseAllData(phone.repo, phone.at(5))
    await sync(phone, cloud, 6); await sync(laptop, cloud, 7)
    expect(await laptop.repo.getAccounts()).toEqual([])
    expect(await amounts(laptop)).toEqual([])
  })

  it('handles more records than fit in one upload or download', async () => {
    const cloud = new MemoryRemote()
    const phone = device('phone'); const laptop = device('laptop')
    await phone.repo.saveAccount(account)
    await phone.db.transactions.bulkPut(Array.from({ length: 1_203 }, (_, i) => spend(`bulk-${i}`, i + 1)))
    await sync(phone, cloud, 1)
    expect(cloud.pushes).toBe(3)
    await sync(laptop, cloud, 2)
    expect(await laptop.db.transactions.count()).toBe(1_203)
  })

  it('an edit made while uploading is not lost', async () => {
    const { cloud, phone } = await pair()
    await phone.repo.saveTransaction(spend('t1', 1_500))
    cloud.beforePush = async () => { await phone.repo.saveTransaction(spend('t1', 1_600)) }
    await syncOnce(phone.db, cloud, phone.at(10))
    expect(cloud.rows.get('transactions/t1')!.data).toMatchObject({ amount: 1_500 }) // what was ready when it started
    await syncOnce(phone.db, cloud, phone.at(11))
    expect(cloud.rows.get('transactions/t1')!.data).toMatchObject({ amount: 1_600 })
  })
})

describe('data from the cloud is not trusted', () => {
  it('skips records that break the rules, keeps the good ones, and does not get stuck', async () => {
    const cloud = new MemoryRemote()
    const d = device('d')
    await d.repo.saveAccount(account)
    const bad = { ...spend('bad', 100), amount: -5 }
    const huge = { ...spend('huge', 100), amount: 10 ** 15 }
    const wrongId = spend('claims-another-id', 100)
    const base = { updatedAt: '2026-12-22T00:00:00.000Z', deviceId: 'other', deleted: false }
    cloud.inject({ ...base, kind: 'transactions', id: 'bad', data: bad })
    cloud.inject({ ...base, kind: 'transactions', id: 'huge', data: huge })
    cloud.inject({ ...base, kind: 'transactions', id: 'different', data: wrongId })
    cloud.inject({ ...base, kind: 'passwords', id: 'x', data: { secret: 1 } })
    cloud.inject({ ...base, kind: 'transactions', id: 'good', data: spend('good', 321) })
    cloud.inject({ ...base, kind: 'transactions', id: 'junk', data: 'not even an object' })
    await planConnection(d.db, cloud, USER)
    const result = await syncOnce(d.db, cloud, d.at(5))
    expect(result.skipped).toBe(5)
    expect(await amounts(d)).toEqual(['good:321'])
    // Skipped ones do not make the next round re-download forever.
    expect((await syncOnce(d.db, cloud, d.at(6))).skipped).toBe(0)
  })

  it('only the profile setting syncs, never other settings', async () => {
    const cloud = new MemoryRemote()
    const d = device('d')
    await d.db.settings.put({ key: 'device-only', value: 'x' })
    await d.db.settings.put({ key: 'profile', value: { currency: 'MYR', timezone: 'Asia/Kuala_Lumpur' } })
    await planConnection(d.db, cloud, USER)
    await syncOnce(d.db, cloud, d.at(1))
    expect([...cloud.rows.keys()]).toEqual(['settings/profile'])
  })
})
