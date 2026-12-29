import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { STORES_V1 } from '../../src/database/schema'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { eraseAllData } from '../../src/services/budgetService'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Budget, SavingsContribution, SavingsGoal } from '../../src/types'
import { makeState, NOW, tx, TODAY } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

function freshDb(name = `goals-test-${++counter}`) {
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

const goal = (over: Partial<SavingsGoal> = {}): SavingsGoal => ({
  id: 'g1',
  name: 'Laptop',
  targetAmount: 100_000,
  createdAt: NOW,
  ...over,
})
let n = 0
const contribution = (over: Partial<SavingsContribution> = {}): SavingsContribution => ({
  id: `c${++n}`,
  goalId: 'g1',
  amount: 5_000,
  date: TODAY,
  createdAt: NOW,
  ...over,
})
const budget = (over: Partial<Budget> = {}): Budget => ({
  id: 'budget-c1-Food',
  category: 'Food',
  limit: 30_000,
  payCycleId: 'c1',
  ...over,
})

describe('budgets in the repository', () => {
  it('saves, updates (same id) and deletes', async () => {
    const { repo } = freshDb()
    await repo.saveBudget(budget())
    await repo.saveBudget(budget({ limit: 40_000 }))
    expect(await repo.getBudgets()).toEqual([budget({ limit: 40_000 })])
    await repo.deleteBudget('budget-c1-Food')
    expect(await repo.getBudgets()).toEqual([])
  })

  it('rejects a zero limit', async () => {
    const { repo } = freshDb()
    await expect(repo.saveBudget(budget({ limit: 0 }))).rejects.toBeInstanceOf(ZodError)
  })
})

describe('goals in the repository', () => {
  it('saves, updates and lists goals and contributions', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveGoal(goal({ name: 'New laptop' }))
    await repo.saveContribution(contribution())
    expect((await repo.getGoals()).map((g) => g.name)).toEqual(['New laptop'])
    expect(await repo.getContributions()).toHaveLength(1)
  })

  it('rejects bad data', async () => {
    const { repo } = freshDb()
    await expect(repo.saveGoal(goal({ targetAmount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveContribution(contribution({ amount: 0 }))).rejects.toBeInstanceOf(ZodError)
    await expect(repo.saveContribution(contribution({ amount: 10.5 }))).rejects.toBeInstanceOf(ZodError)
  })

  it('deleting a goal also deletes its contributions, and only its own', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveGoal(goal({ id: 'g2', name: 'Trip' }))
    await repo.saveContribution(contribution())
    await repo.saveContribution(contribution({ goalId: 'g2' }))
    await repo.deleteGoal('g1')
    expect((await repo.getGoals()).map((g) => g.id)).toEqual(['g2'])
    expect((await repo.getContributions()).map((c) => c.goalId)).toEqual(['g2'])
  })

  it('deleting a goal is all or nothing', async () => {
    const { repo, db } = freshDb()
    await repo.saveGoal(goal())
    await repo.saveContribution(contribution())
    // Make the second step fail, after the contributions were already deleted inside the transaction.
    vi.spyOn(db.savingsGoals, 'delete').mockRejectedValueOnce(new Error('disk full'))
    await expect(repo.deleteGoal('g1')).rejects.toThrow('disk full')
    expect(await repo.getGoals()).toHaveLength(1)
    expect(await repo.getContributions()).toHaveLength(1) // rolled back, not lost
  })

  it('includes contributions when loading the engine state', async () => {
    const { repo } = freshDb()
    const base = makeState()
    await repo.saveAccount(base.accounts[0])
    await repo.savePayCycle(base.payCycle)
    await repo.saveContribution(contribution({ amount: 7_000 }))
    const loaded = await repo.loadState(TODAY)
    expect(loaded?.contributions.map((c) => c.amount)).toEqual([7_000])
  })
})

describe('backup with goals', () => {
  it('round-trips budgets, goals and contributions', async () => {
    const source = freshDb()
    // A budget always belongs to a real cycle, and a backup that says otherwise is refused on import.
    await source.repo.savePayCycle({ id: 'c1', startDate: '2026-12-10', endDate: '2027-01-09', income: 0 })
    await source.repo.saveBudget(budget())
    await source.repo.saveGoal(goal())
    await source.repo.saveContribution(contribution())
    const backup = JSON.parse(JSON.stringify(await source.repo.exportBackup(NOW)))

    const target = freshDb()
    await target.repo.importBackup(backup)
    expect(await target.repo.getBudgets()).toHaveLength(1)
    expect(await target.repo.getGoals()).toEqual([goal()])
    expect(await target.repo.getContributions()).toHaveLength(1)
  })

  it('still imports a backup made before goals existed', async () => {
    const { repo } = freshDb()
    await repo.saveGoal(goal()) // should be replaced by the import
    await repo.importBackup({
      app: 'budget-app',
      version: 1,
      exportedAt: NOW,
      data: {
        accounts: [],
        transactions: [],
        commitments: [],
        wishlistHolds: [],
        budgets: [],
        payCycles: [],
        settings: [],
        // no savingsGoals or savingsContributions: this is the old format
      },
    })
    expect(await repo.getGoals()).toEqual([])
    expect(await repo.getContributions()).toEqual([])
  })
})

describe('database upgrade from version 1', () => {
  it('keeps existing data and adds the new tables', async () => {
    const name = `upgrade-${++counter}`
    names.push(name)

    // The database exactly as it was before Part 2.
    const old = new Dexie(name)
    old.version(1).stores(STORES_V1)
    await old.table('transactions').put(tx({ type: 'expense', amount: 1_234, date: TODAY }))
    old.close()

    const { repo } = freshDb(name)
    expect(await repo.getTransactions()).toHaveLength(1)
    await repo.saveGoal(goal())
    await repo.saveContribution(contribution())
    expect(await repo.getGoals()).toHaveLength(1)
    expect((await repo.getTransactions())[0].amount).toBe(1_234)
  })
})

describe('store: budgets and goals', () => {
  async function ready(balance = 100_000) {
    const { db, repo } = freshDb()
    const store = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await store.getState().load()
    await store.getState().completeSetup({
      name: 'Sam',
      openingBalance: balance,
      startDate: '2026-12-21',
      endDate: '2027-01-19',
    })
    return { db, repo, store }
  }

  it('saves and removes a budget, and loads it again', async () => {
    const { store, repo } = await ready()
    const cycleId = store.getState().state!.payCycle.id
    await store.getState().saveBudget(budget({ payCycleId: cycleId }))
    expect(store.getState().budgets).toHaveLength(1)

    const reloaded = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await reloaded.getState().load()
    expect(reloaded.getState().budgets).toHaveLength(1)

    await store.getState().deleteBudget('budget-c1-Food')
    expect(store.getState().budgets).toEqual([])
  })

  it('saving lowers what is available but not the balance', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 30_000)
    const s = store.getState().snapshot!
    expect(s.currentBalance).toBe(100_000)
    expect(s.savedAmount).toBe(30_000)
    expect(s.availableBalance).toBe(70_000)
    expect(s.dailyAllowance).toBe(2_333) // RM700 / 30 days
  })

  it('cannot save more than is available', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await expect(store.getState().addContribution('g1', 100_001)).rejects.toThrow(/available to save/)
    expect(store.getState().snapshot!.savedAmount).toBe(0)
    // Saving exactly everything that is available is allowed.
    await store.getState().addContribution('g1', 100_000)
    expect(store.getState().snapshot!.availableBalance).toBe(0)
  })

  it('cannot withdraw more than that goal holds, and a withdrawal gives the money back', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().saveGoal(goal({ id: 'g2', name: 'Trip' }))
    await store.getState().addContribution('g1', 10_000)
    await store.getState().addContribution('g2', 50_000)

    // g1 holds only RM100, even though RM500 sits in the other goal.
    await expect(store.getState().addContribution('g1', -20_000)).rejects.toThrow()
    await store.getState().addContribution('g1', -4_000)
    expect(store.getState().snapshot!.savedAmount).toBe(56_000)
    expect(store.getState().snapshot!.availableBalance).toBe(44_000)
  })

  it('refuses a contribution to a goal that does not exist', async () => {
    const { store } = await ready()
    await expect(store.getState().addContribution('nope', 1_000)).rejects.toThrow(/no longer exists/)
  })

  it('deleting a goal frees the money it held', async () => {
    const { store } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 25_000)
    await store.getState().deleteGoal('g1')
    expect(store.getState().goals).toEqual([])
    expect(store.getState().snapshot!.availableBalance).toBe(100_000)
  })

  it('erasing all data clears budgets and goals too', async () => {
    const { store, repo } = await ready()
    await store.getState().saveGoal(goal())
    await store.getState().addContribution('g1', 1_000)
    await store.getState().saveBudget(budget())
    await eraseAllData(repo, NOW)
    expect(await repo.getGoals()).toEqual([])
    expect(await repo.getContributions()).toEqual([])
    expect(await repo.getBudgets()).toEqual([])
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(store.getState().goals).toEqual([])
    expect(store.getState().budgets).toEqual([])
  })
})
