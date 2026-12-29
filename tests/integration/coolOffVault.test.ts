import 'fake-indexeddb/auto'
import { afterEach, describe, expect, it, vi } from 'vitest'
import { ZodError } from 'zod'
import { BudgetDatabase } from '../../src/database/db'
import { LocalBudgetRepository } from '../../src/repositories/LocalBudgetRepository'
import { createBudgetStore } from '../../src/stores/budgetStore'
import type { SavingsGoal } from '../../src/types'
import { buildHold } from '../../src/engine/impulseGuardrail'
import { NOW, tx } from '../unit/helpers'

let counter = 0
const opened: BudgetDatabase[] = []

async function ready(balance = 100_000) {
  const db = new BudgetDatabase(`vault-test-${++counter}`)
  opened.push(db)
  const repo = new LocalBudgetRepository(db)
  const clock = { current: new Date('2026-12-21T04:00:00.000Z') }
  const store = createBudgetStore(repo, () => clock.current)
  await store.getState().load()
  await store.getState().completeSetup({ name: 'Sam', openingBalance: balance, startDate: '2026-12-21', endDate: '2027-01-19' })
  return { db, repo, store, clock }
}

afterEach(async () => {
  vi.restoreAllMocks()
  for (const db of opened.splice(0)) await db.delete()
})

const goal: SavingsGoal = { id: 'g1', name: 'Laptop', targetAmount: 300_000, createdAt: NOW }
const phone = { itemName: 'Headphones', amount: 30_000, category: 'Shopping' }

describe('creating a hold', () => {
  it('sets the money aside and lowers the allowance', async () => {
    const { store } = await ready()
    await store.getState().createHold(phone)
    const s = store.getState().snapshot!
    expect(s.heldAmount).toBe(30_000)
    expect(s.availableBalance).toBe(70_000)
    expect(s.currentBalance).toBe(100_000) // nothing was spent
    expect(s.dailyAllowance).toBe(2_333) // RM700 over 30 days
  })

  it('cannot hold more than is available', async () => {
    const { store } = await ready()
    await expect(store.getState().createHold({ ...phone, amount: 100_001 })).rejects.toThrow(/available to set aside/)
    expect(store.getState().state!.wishlistHolds).toEqual([])
    await store.getState().createHold({ ...phone, amount: 100_000 }) // exactly everything is fine
    expect(store.getState().snapshot!.availableBalance).toBe(0)
  })

  it('counts already-held money, so two holds cannot exceed what you have', async () => {
    const { store } = await ready()
    await store.getState().createHold({ ...phone, amount: 80_000 })
    await expect(store.getState().createHold({ ...phone, amount: 30_000 })).rejects.toThrow(/Only RM200.00/)
  })

  it('releases the money by itself after 24 hours', async () => {
    const { store, clock } = await ready()
    await store.getState().createHold(phone)
    clock.current = new Date('2026-12-22T04:00:01.000Z') // just over a day later
    await store.getState().load()
    expect(store.getState().snapshot!.heldAmount).toBe(0)
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding') // still waiting for a decision
  })
})

describe('resolving a hold', () => {
  async function withHold() {
    const ctx = await ready()
    await ctx.store.getState().createHold(phone)
    return { ...ctx, id: ctx.store.getState().state!.wishlistHolds[0].id }
  }

  it('buying records the expense in the hold\'s category and releases the hold', async () => {
    const { store, id } = await withHold()
    await store.getState().resolveHold(id, { kind: 'purchased' })
    const s = store.getState()
    expect(s.state!.wishlistHolds[0].status).toBe('purchased')
    expect(s.state!.transactions).toHaveLength(1)
    expect(s.state!.transactions[0]).toMatchObject({ type: 'expense', amount: 30_000, category: 'Shopping', description: 'Headphones', date: '2026-12-21' })
    expect(s.snapshot!.heldAmount).toBe(0)
    expect(s.snapshot!.currentBalance).toBe(70_000)
    expect(s.snapshot!.availableBalance).toBe(70_000) // spent once, not held and spent
    expect(s.snapshot!.spentToday).toBe(30_000)
  })

  it('skipping frees the money and records nothing', async () => {
    const { store, id } = await withHold()
    await store.getState().resolveHold(id, { kind: 'skipped' })
    const s = store.getState()
    expect(s.state!.wishlistHolds[0].status).toBe('skipped')
    expect(s.state!.transactions).toEqual([])
    expect(s.snapshot!.availableBalance).toBe(100_000)
  })

  it('moving to a goal sets the money aside there instead, without spending it', async () => {
    const { store, id } = await withHold()
    await store.getState().saveGoal(goal)
    await store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })
    const s = store.getState()
    expect(s.state!.wishlistHolds[0]).toMatchObject({ status: 'skipped_to_goal', goalId: 'g1' })
    expect(s.snapshot!.heldAmount).toBe(0)
    expect(s.snapshot!.savedAmount).toBe(30_000)
    expect(s.snapshot!.availableBalance).toBe(70_000) // the same RM300 stays out of reach, now in the goal
    expect(s.snapshot!.currentBalance).toBe(100_000)
  })

  it('moving an expired hold to a goal works too', async () => {
    const { store, id, clock } = await withHold()
    await store.getState().saveGoal(goal)
    clock.current = new Date('2026-12-23T04:00:00.000Z')
    await store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })
    expect(store.getState().snapshot!.savedAmount).toBe(30_000)
  })

  it('refuses a goal that does not exist, leaving the hold untouched', async () => {
    const { store, id } = await withHold()
    await expect(store.getState().resolveHold(id, { kind: 'goal', goalId: 'nope' })).rejects.toThrow(/no longer exists/)
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding')
  })

  it('moves an active hold to a goal even when its money is all that is left', async () => {
    const { store, repo, id } = await withHold()
    await store.getState().saveGoal(goal)
    await store.getState().saveTransaction(tx({ type: 'expense', amount: 70_000, date: '2026-12-21', accountId: 'account-main' }))
    expect(store.getState().snapshot!.availableBalance).toBe(0) // only the held RM300 remains
    await store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })
    expect(store.getState().snapshot!.savedAmount).toBe(30_000)
    expect(await repo.getContributions()).toHaveLength(1)
  })

  it('refuses to move an expired hold to a goal when the money has since been spent', async () => {
    const { store, repo, id, clock } = await withHold()
    await store.getState().saveGoal(goal)
    clock.current = new Date('2026-12-22T05:00:00.000Z') // the hold has expired, so its money is free
    await store.getState().saveTransaction(tx({ type: 'expense', amount: 90_000, date: '2026-12-22', accountId: 'account-main' }))
    expect(store.getState().snapshot!.availableBalance).toBe(10_000)
    await expect(store.getState().resolveHold(id, { kind: 'goal', goalId: 'g1' })).rejects.toThrow(/Only RM100.00 is available/)
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding')
    expect(await repo.getContributions()).toEqual([])
  })

  it('cannot be resolved twice', async () => {
    const { store, id } = await withHold()
    await store.getState().resolveHold(id, { kind: 'purchased' })
    await expect(store.getState().resolveHold(id, { kind: 'purchased' })).rejects.toThrow(/already purchased/)
    await expect(store.getState().resolveHold(id, { kind: 'skipped' })).rejects.toThrow(/already/)
    expect(store.getState().state!.transactions).toHaveLength(1) // not charged twice
  })

  it('refuses a hold that is not there', async () => {
    const { store } = await ready()
    await expect(store.getState().resolveHold('nope', { kind: 'skipped' })).rejects.toThrow(/no longer in the vault/)
  })

  it('is all or nothing: a failure writing the expense leaves the hold open', async () => {
    const { store, db, id } = await withHold()
    vi.spyOn(db.transactions, 'put').mockRejectedValueOnce(new Error('disk full'))
    await expect(store.getState().resolveHold(id, { kind: 'purchased' })).rejects.toThrow('disk full')
    await store.getState().load()
    expect(store.getState().state!.wishlistHolds[0].status).toBe('holding')
    expect(store.getState().state!.transactions).toEqual([])
  })
})

describe('repository.resolveHold', () => {
  it('rejects a hold that is still marked holding, and unknown holds', async () => {
    const { repo } = await ready()
    const h = buildHold({ id: 'h1', itemName: 'x', amount: 100, category: 'Shopping', nowIso: NOW })
    await repo.saveWishlistHold(h)
    await expect(repo.resolveHold({ hold: h })).rejects.toThrow(/still be holding/)
    await expect(repo.resolveHold({ hold: { ...h, id: 'zzz', status: 'skipped' } })).rejects.toThrow(/not found/)
    await expect(repo.resolveHold({ hold: { ...h, status: 'skipped' }, transaction: tx({ type: 'expense', amount: -5, date: '2026-12-21' }) })).rejects.toBeInstanceOf(ZodError)
    expect((await repo.getWishlistHolds())[0].status).toBe('holding')
  })
})
