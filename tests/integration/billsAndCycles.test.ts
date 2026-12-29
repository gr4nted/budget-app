import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { STORES_V1, STORES_V2 } from '../../src/database/schema'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Commitment, RecurringCommitment } from '../../src/types'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

function freshDb(name = `bills-test-${++counter}`) {
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  return { db, name, repo: new LocalBudgetRepository(db) }
}

afterEach(async () => {
  vi.restoreAllMocks()
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

const recurring = (over: Partial<RecurringCommitment> = {}): RecurringCommitment => ({
  id: 'r1',
  name: 'Rent',
  amount: 40_000,
  category: 'Bills',
  frequency: 'monthly',
  startDate: '2026-12-25',
  active: true,
  createdAt: NOW,
  ...over,
})

/** Store at 21 Dec 2026, MYT, with RM1,000 and a cycle of 21 Dec to 19 Jan. */
async function ready(balance = 100_000) {
  const { db, repo } = freshDb()
  const clock = { current: new Date('2026-12-21T04:00:00.000Z') }
  const store = createBudgetStore(repo, () => clock.current)
  await store.getState().load()
  await store.getState().completeSetup({ name: 'Sam', openingBalance: balance, startDate: '2026-12-21', endDate: '2027-01-19' })
  return { db, repo, store, clock }
}

describe('recurring commitments in the repository', () => {
  it('saves, updates and rejects bad data', async () => {
    const { repo } = freshDb()
    await repo.saveRecurringCommitment(recurring())
    await repo.saveRecurringCommitment(recurring({ amount: 45_000 }))
    expect((await repo.getRecurringCommitments()).map((r) => r.amount)).toEqual([45_000])
    await expect(repo.saveRecurringCommitment(recurring({ amount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveRecurringCommitment(recurring({ frequency: 'daily' as never }))).rejects.toBeInstanceOf(ZodError)
  })

  it('deleting a template removes its unpaid bills but keeps paid history and other bills', async () => {
    const { repo } = freshDb()
    const bill = (id: string, over: Partial<Commitment>): Commitment => ({
      id, name: 'Rent', amount: 40_000, dueDate: '2026-12-25', category: 'Bills', status: 'upcoming', ...over,
    })
    await repo.saveRecurringCommitment(recurring())
    await repo.saveCommitment(bill('b-unpaid', { recurringId: 'r1' }))
    await repo.saveCommitment(bill('b-paid', { recurringId: 'r1', status: 'paid' }))
    await repo.saveCommitment(bill('b-other', { recurringId: 'r2' }))
    await repo.saveCommitment(bill('b-oneoff', {}))
    await repo.deleteRecurringCommitment('r1')
    expect((await repo.getCommitments()).map((c) => c.id).sort()).toEqual(['b-oneoff', 'b-other', 'b-paid'])
    expect(await repo.getRecurringCommitments()).toEqual([])
  })

  it('applyCommitmentChanges is all or nothing', async () => {
    const { repo } = freshDb()
    const ok: Commitment = { id: 'a', name: 'A', amount: 100, dueDate: '2026-12-25', category: 'Bills', status: 'upcoming' }
    await repo.saveCommitment(ok)
    const bad = { ...ok, id: 'b', amount: -5 }
    await expect(repo.applyCommitmentChanges({ upsert: [bad], remove: ['a'] })).rejects.toBeInstanceOf(ZodError)
    expect((await repo.getCommitments()).map((c) => c.id)).toEqual(['a']) // the removal did not happen either
  })
})

describe('starting a cycle in the repository', () => {
  const base = { id: 'cycle-2027-01-20', startDate: '2027-01-20', endDate: '2027-02-18', income: 0 }

  it('is all or nothing', async () => {
    const { repo, db } = freshDb()
    await repo.savePayCycle({ id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-19', income: 0 })
    vi.spyOn(db.budgets, 'bulkPut').mockRejectedValueOnce(new Error('disk full'))
    await expect(
      repo.startCycle({
        cycle: base,
        previous: { id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-10', income: 0 },
        income: tx({ type: 'income', amount: 10_000, date: '2027-01-20' }),
        budgets: [{ id: 'budget-x-Food', category: 'Food', limit: 1_000, payCycleId: base.id }],
      }),
    ).rejects.toThrow('disk full')
    const cycles = await repo.getPayCycles()
    expect(cycles.map((c) => c.id)).toEqual(['cycle-2026-12-21'])
    expect(cycles[0].endDate).toBe('2027-01-19') // the old cycle was not shortened
    expect(await repo.getTransactions()).toEqual([])
  })

  it('writes the cycle, the shortened previous one, the income and the budgets together', async () => {
    const { repo } = freshDb()
    await repo.savePayCycle({ id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-19', income: 0 })
    await repo.startCycle({
      cycle: base,
      previous: { id: 'cycle-2026-12-21', startDate: '2026-12-21', endDate: '2027-01-19', income: 0 },
      income: tx({ type: 'income', amount: 10_000, date: '2027-01-20' }),
      budgets: [{ id: 'budget-x-Food', category: 'Food', limit: 1_000, payCycleId: base.id }],
    })
    expect(await repo.getPayCycles()).toHaveLength(2)
    expect(await repo.getTransactions()).toHaveLength(1)
    expect(await repo.getBudgets()).toHaveLength(1)
  })
})

describe('backup and upgrade', () => {
  it('round-trips recurring commitments, and still imports a backup without them', async () => {
    const source = freshDb()
    await source.repo.saveRecurringCommitment(recurring())
    const backup = JSON.parse(JSON.stringify(await source.repo.exportBackup(NOW)))
    const target = freshDb()
    await target.repo.importBackup(backup)
    expect(await target.repo.getRecurringCommitments()).toEqual([recurring()])

    delete backup.data.recurringCommitments
    await target.repo.importBackup(backup)
    expect(await target.repo.getRecurringCommitments()).toEqual([])
  })

  it('upgrades a version 2 database and keeps its goals and transactions', async () => {
    const name = `upgrade-v2-${++counter}`
    names.push(name)
    const old = new Dexie(name)
    old.version(1).stores(STORES_V1)
    old.version(2).stores(STORES_V2)
    await old.table('transactions').put(tx({ type: 'expense', amount: 1_234, date: '2026-12-21' }))
    await old.table('savingsGoals').put({ id: 'g1', name: 'Laptop', targetAmount: 100_000, createdAt: NOW })
    old.close()

    const { repo } = freshDb(name)
    expect(await repo.getTransactions()).toHaveLength(1)
    expect(await repo.getGoals()).toHaveLength(1)
    await repo.saveRecurringCommitment(recurring())
    expect(await repo.getRecurringCommitments()).toHaveLength(1)
  })
})

describe('store: recurring bills', () => {
  it('generates this cycle\'s bill and reserves it, lowering the allowance', async () => {
    const { store } = await ready()
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_333)
    await store.getState().saveRecurring(recurring())
    const s = store.getState()
    expect(s.state!.commitments.map((c) => c.dueDate)).toEqual(['2026-12-25']) // 25 Jan is after the cycle
    expect(s.snapshot!.reservedAmount).toBe(40_000)
    expect(s.snapshot!.availableBalance).toBe(60_000)
    expect(s.snapshot!.dailyAllowance).toBe(2_000) // RM600 over 30 days
  })

  it('paying a bill records a non-discretionary expense and releases the reservation', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    const id = store.getState().state!.commitments[0].id
    await store.getState().payCommitment(id)
    const s = store.getState()
    expect(s.state!.commitments[0].status).toBe('paid')
    expect(s.state!.transactions).toHaveLength(1)
    expect(s.state!.transactions[0]).toMatchObject({ type: 'expense', amount: 40_000, category: 'Bills', commitmentId: id })
    expect(s.snapshot!.reservedAmount).toBe(0)
    expect(s.snapshot!.currentBalance).toBe(60_000)
    expect(s.snapshot!.spentToday).toBe(0) // a bill is not today's discretionary spending
    // Reloading must not bring the paid bill back.
    await store.getState().load()
    expect(store.getState().state!.commitments).toHaveLength(1)
  })

  it('cannot pay a bill twice', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    const id = store.getState().state!.commitments[0].id
    await store.getState().payCommitment(id)
    await expect(store.getState().payCommitment(id)).rejects.toThrow(/already paid/)
    expect(store.getState().state!.transactions).toHaveLength(1)
  })

  it('skipping releases the money without recording spending', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().skipCommitment(store.getState().state!.commitments[0].id)
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
    expect(store.getState().state!.transactions).toEqual([])
  })

  it('pausing removes the unpaid bill, and resuming brings it back', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().saveRecurring(recurring({ active: false }))
    expect(store.getState().state!.commitments).toEqual([])
    await store.getState().saveRecurring(recurring({ active: true }))
    expect(store.getState().state!.commitments).toHaveLength(1)
  })

  it('editing the amount updates the unpaid bill', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().saveRecurring(recurring({ amount: 50_000 }))
    expect(store.getState().snapshot!.reservedAmount).toBe(50_000)
  })

  it('deleting the template frees the reservation', async () => {
    const { store } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().deleteRecurring('r1')
    expect(store.getState().state!.commitments).toEqual([])
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
  })

  it('a one-off bill can be added, edited and deleted', async () => {
    const { store } = await ready()
    const fee: Commitment = { id: 'fee', name: 'Library fine', amount: 2_000, dueDate: '2026-12-30', category: 'Others', status: 'upcoming' }
    await store.getState().saveCommitment(fee)
    expect(store.getState().snapshot!.reservedAmount).toBe(2_000)
    await store.getState().saveCommitment({ ...fee, amount: 3_000 })
    expect(store.getState().snapshot!.reservedAmount).toBe(3_000)
    await store.getState().deleteCommitment('fee')
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
  })

  it('generates bills for a new cycle once that cycle is the current one', async () => {
    const { store, clock } = await ready()
    await store.getState().saveRecurring(recurring())
    await store.getState().startCycle({ startDate: '2026-12-26', endDate: '2027-01-25', income: 0, copyBudgets: false })
    // Still 21 Dec: the running cycle now ends on the 25th, so only December's bill belongs to it.
    expect(store.getState().state!.commitments.map((c) => c.dueDate)).toEqual(['2026-12-25'])

    clock.current = new Date('2026-12-26T04:00:00.000Z')
    await store.getState().load()
    const dates = store.getState().state!.commitments.map((c) => c.dueDate).sort()
    expect(dates).toEqual(['2026-12-25', '2027-01-25']) // the unpaid December bill stays overdue; January joins
  })
})

describe('store: pay cycles', () => {
  it('starting a cycle recalculates the allowance, shortening the running one', async () => {
    const { store, clock } = await ready()
    clock.current = new Date('2027-01-19T04:00:00.000Z') // last day of the first cycle
    await store.getState().load()
    expect(store.getState().snapshot!.remainingDays).toBe(1)

    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: false })
    clock.current = new Date('2027-01-20T04:00:00.000Z')
    await store.getState().load()
    const s = store.getState()
    expect(s.state!.payCycle.startDate).toBe('2027-01-20')
    expect(s.snapshot!.remainingDays).toBe(30)
    expect(s.cycles).toHaveLength(2)
    expect(s.snapshot!.dailyAllowance).toBe(3_333) // balance carries over: RM1,000 over 30 days
  })

  it('records the allowance as income, which counts from the cycle\'s first day', async () => {
    const { store, clock } = await ready()
    await store.getState().startCycle({ startDate: '2026-12-22', endDate: '2027-01-20', income: 50_000, copyBudgets: false })
    // Today is still 21 Dec: the running cycle was shortened, and the income is dated tomorrow.
    expect(store.getState().state!.payCycle.endDate).toBe('2026-12-21')
    expect(store.getState().snapshot!.currentBalance).toBe(100_000)
    expect(store.getState().cycles.at(-1)!.income).toBe(50_000)

    clock.current = new Date('2026-12-22T04:00:00.000Z')
    await store.getState().load()
    expect(store.getState().state!.payCycle.startDate).toBe('2026-12-22')
    expect(store.getState().snapshot!.currentBalance).toBe(150_000)
  })

  it('copies budgets to the new cycle when asked', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget({ id: `budget-${cycleId}-Food`, category: 'Food', limit: 30_000, payCycleId: cycleId })
    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: true })
    const budgets = await repo.getBudgets()
    expect(budgets.map((b) => [b.payCycleId, b.category, b.limit]).sort()).toEqual([
      ['cycle-2026-12-21', 'Food', 30_000],
      ['cycle-2027-01-20', 'Food', 30_000],
    ])
  })

  it('does not copy budgets when not asked', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget({ id: `budget-${cycleId}-Food`, category: 'Food', limit: 30_000, payCycleId: cycleId })
    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: false })
    expect(await repo.getBudgets()).toHaveLength(1)
  })

  it('rejects an invalid new cycle and changes nothing', async () => {
    const { store, repo } = await ready()
    await expect(
      store.getState().startCycle({ startDate: '2026-12-21', endDate: '2027-02-18', income: 0, copyBudgets: false }),
    ).rejects.toThrow(/start after/)
    expect(await repo.getPayCycles()).toHaveLength(1)
  })

  it('editing the end date recalculates the allowance', async () => {
    const { store } = await ready()
    await store.getState().editCycle({ endDate: '2027-01-04', income: 0 }) // 15 days
    expect(store.getState().snapshot!.remainingDays).toBe(15)
    expect(store.getState().snapshot!.dailyAllowance).toBe(6_666)
    await expect(store.getState().editCycle({ endDate: '2026-12-01', income: 0 })).rejects.toThrow(/on or after/)
  })

  it('erasing everything clears bills and cycles too', async () => {
    const { store, repo } = await ready()
    await store.getState().saveRecurring(recurring())
    await eraseAllData(repo, NOW)
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(await repo.getRecurringCommitments()).toEqual([])
    expect(await repo.getCommitments()).toEqual([])
    expect(await repo.getPayCycles()).toEqual([])
  })
})
