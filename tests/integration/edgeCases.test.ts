import 'fake-indexeddb/auto'
import Dexie from 'dexie'
import { afterEach, describe, expect, it } from 'vitest'
import { BudgetDatabase } from '../../src/database/db'
import { calculateBudgetProgress } from '../../src/engine/budgets'
import { spendingByCategory } from '../../src/engine/categoryBreakdown'
import { attentionCount, commitmentCoverage, healthIndicators } from '../../src/engine/healthIndicators'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { Commitment, Transaction } from '../../src/types'
import { NOW } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []
const names: string[] = []

afterEach(async () => {
  for (const db of opened.splice(0)) await db.delete()
  for (const name of names.splice(0)) await Dexie.delete(name)
})

function freshDb(name = `edge-test-${++counter}`) {
  const db = new BudgetDatabase(name)
  opened.push(db)
  names.push(name)
  return { db, name, repo: new LocalBudgetRepository(db) }
}

/** 21 Dec 2026 (MYT), RM1,000 opening balance, cycle 21 Dec to 19 Jan: 30 days, so RM33.33 a day. */
async function ready(balance = 100_000) {
  const { db, name, repo } = freshDb()
  const clock = { current: new Date('2026-12-21T04:00:00.000Z') }
  const store = createBudgetStore(repo, () => clock.current)
  await store.getState().load()
  await store.getState().completeSetup({ name: 'Sam', openingBalance: balance, startDate: '2026-12-21', endDate: '2027-01-19' })
  return { db, name, repo, store, clock }
}

let n = 0
const money = (type: Transaction['type'], amount: number, date: string, category = 'Food'): Transaction => ({
  id: `t${++n}`,
  accountId: 'main',
  type,
  amount,
  category,
  description: '',
  date,
  createdAt: NOW,
})

/** The setup creates the account; use its real id. */
async function withAccountId(store: Awaited<ReturnType<typeof ready>>['store'], t: Transaction) {
  return { ...t, accountId: store.getState().state!.accounts[0].id }
}

const bill = (id: string, amount: number, dueDate: string): Commitment => ({
  id, name: id, amount, dueDate, category: 'Bills', status: 'upcoming',
})

describe('refunds', () => {
  it('a refund bigger than the spending never makes a category or budget negative', async () => {
    const { store } = await ready()
    const s = store.getState()
    await s.saveTransaction(await withAccountId(store, money('expense', 5_000, '2026-12-21')))
    await s.saveTransaction(await withAccountId(store, money('refund', 8_000, '2026-12-21')))
    await s.saveBudget({ id: 'cycle-2026-12-21:Food', category: 'Food', limit: 10_000, payCycleId: 'cycle-2026-12-21' })

    const { state, snapshot, budgets, todayLocal } = store.getState()
    // The refund is money back, so the balance rises by the net RM30.
    expect(snapshot!.currentBalance).toBe(103_000)
    // Net spending in Food is -RM30. It is hidden rather than shown as a negative.
    expect(spendingByCategory(state!.transactions, state!.payCycle, todayLocal)).toEqual([])
    const [food] = calculateBudgetProgress(budgets, state!.transactions, state!.payCycle, todayLocal)
    expect(food.spent).toBe(0)
    expect(food.remaining).toBe(10_000)
    expect(food.status).toBe('ok')
    // Today's net spending is -RM30, so the day's allowance is unchanged and RM30 more is left today.
    expect(snapshot!.dailyAllowance).toBe(3_333)
    expect(snapshot!.remainingToday).toBe(6_333)
  })
})

describe('changing the pay cycle after spending', () => {
  it('keeps every transaction and only changes the days left', async () => {
    const { store } = await ready()
    const s = store.getState()
    await s.saveTransaction(await withAccountId(store, money('expense', 2_000, '2026-12-20'))) // before the cycle
    await s.saveTransaction(await withAccountId(store, money('expense', 3_000, '2026-12-21')))
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_266) // 98,000 / 30 days, rounded down
    expect(store.getState().snapshot!.totalSpent).toBe(3_000) // the 20th is not in this cycle

    await store.getState().editCycle({ endDate: '2027-01-09', income: 0 }) // 20 days left
    const after = store.getState()
    expect(after.state!.transactions).toHaveLength(2)
    expect(after.snapshot!.currentBalance).toBe(95_000)
    expect(after.snapshot!.remainingDays).toBe(20)
    expect(after.snapshot!.dailyAllowance).toBe(4_900) // 98,000 / 20
    expect(after.snapshot!.totalSpent).toBe(3_000)
  })

  it('refuses an end date before the start', async () => {
    const { store } = await ready()
    await expect(store.getState().editCycle({ endDate: '2026-12-20', income: 0 })).rejects.toThrow()
  })
})

describe('deleting a transaction from an earlier cycle', () => {
  it('gives the money back to the balance, and so to the new cycle allowance', async () => {
    const { store, clock } = await ready()
    const old = await withAccountId(store, money('expense', 4_000, '2026-12-30'))
    await store.getState().saveTransaction(old)

    clock.current = new Date('2027-01-20T04:00:00.000Z') // the old cycle ended yesterday
    await store.getState().startCycle({ startDate: '2027-01-20', endDate: '2027-02-18', income: 0, copyBudgets: false })
    expect(store.getState().snapshot!.currentBalance).toBe(96_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_200) // 96,000 / 30 days

    await store.getState().deleteTransaction(old.id)
    expect(store.getState().snapshot!.currentBalance).toBe(100_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(3_333)
  })
})

describe('more bills than money', () => {
  it('shows an allowance of zero, a negative available balance and no broken numbers', async () => {
    const { store } = await ready()
    await store.getState().saveCommitment(bill('big', 150_000, '2026-12-25'))
    const { state, snapshot, forecast, budgets, goals, todayLocal } = store.getState()

    expect(snapshot!.availableBalance).toBe(-50_000)
    expect(snapshot!.dailyAllowance).toBe(0)
    expect(snapshot!.remainingToday).toBe(0)
    for (const value of [...Object.values(snapshot!), ...Object.values(forecast!)]) {
      if (typeof value === 'number') expect(Number.isFinite(value)).toBe(true)
    }
    expect(forecast!.projectedEndAvailable).toBeLessThan(0)
    expect(forecast!.onTrack).toBe(false)

    const indicators = healthIndicators({ state: state!, snapshot: snapshot!, budgets, goals, todayLocal })
    expect(indicators.find((i) => i.id === 'coverage')!.status).toBe('concern')
    expect(attentionCount(indicators)).toBeGreaterThanOrEqual(1)
    expect(commitmentCoverage({ state: state!, snapshot: snapshot!, budgets, goals, todayLocal }).status).toBe('concern')
  })
})

describe('several bills on the same day', () => {
  it('reserves them together and paying each one leaves the allowance alone', async () => {
    const { store } = await ready()
    await store.getState().saveCommitment(bill('rent', 30_000, '2026-12-25'))
    await store.getState().saveCommitment(bill('phone', 20_000, '2026-12-25'))
    expect(store.getState().snapshot!.reservedAmount).toBe(50_000)
    expect(store.getState().snapshot!.availableBalance).toBe(50_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(1_666) // 50,000 / 30

    await store.getState().payCommitment('rent')
    expect(store.getState().snapshot!.currentBalance).toBe(70_000)
    expect(store.getState().snapshot!.reservedAmount).toBe(20_000)
    expect(store.getState().snapshot!.dailyAllowance).toBe(1_666)

    await store.getState().payCommitment('phone')
    expect(store.getState().snapshot!.currentBalance).toBe(50_000)
    expect(store.getState().snapshot!.reservedAmount).toBe(0)
    expect(store.getState().snapshot!.dailyAllowance).toBe(1_666)
    expect(store.getState().snapshot!.remainingToday).toBe(1_666) // paying bills is not spending

    await expect(store.getState().payCommitment('rent')).rejects.toThrow(/already paid/)
  })
})

describe('browser storage cleared', () => {
  it('goes back to the setup screen instead of failing', async () => {
    const { db, name } = await ready()
    await db.delete() // what "Clear site data" does
    const reopened = new BudgetDatabase(name)
    opened.push(reopened)
    const repo = new LocalBudgetRepository(reopened)
    const store = createBudgetStore(repo, () => new Date('2026-12-21T04:00:00.000Z'))
    await store.getState().load()
    expect(store.getState().status).toBe('needs-setup')
    expect(store.getState().error).toBeNull()
  })
})
