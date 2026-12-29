import { create } from 'zustand'
import { calculateSnapshot } from '../engine/calculateSnapshot'
import { copyBudgets, planCycleEdit, planNewCycle } from '../engine/cycles'
import { buildHold } from '../engine/impulseGuardrail'
import { planRecurringSync } from '../engine/recurrence'
import { calculateForecast, type Forecast } from '../engine/forecasting'
import type { BudgetRepository } from '../repositories/BudgetRepository'
import type {
  Budget,
  BudgetSnapshot,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Sen,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'
import {
  accountSchema,
  contributionSchema,
  payCycleSchema,
  userProfileSchema,
} from '../types/schemas'
import { getTodayLocal } from '../utils/dates'
import { formatMYR } from '../utils/money'
import { sum } from '../engine/transactionMath'
import { EMPTY_FILTERS, type TransactionFilters } from '../utils/transactionFilters'
import { errorMessage } from '../utils/errors'

export const MAIN_ACCOUNT_ID = 'account-main'
export const DEFAULT_TIMEZONE = 'Asia/Kuala_Lumpur'

export interface SetupInput {
  name?: string
  openingBalance: Sen
  startDate: LocalDate
  endDate: LocalDate
}

export interface StartCycleInput {
  startDate: LocalDate
  endDate: LocalDate
  /** Allowance or pay received. 0 records nothing. */
  income: Sen
  copyBudgets: boolean
}

export type HoldOutcome =
  | { kind: 'purchased' }
  | { kind: 'skipped' }
  | { kind: 'goal'; goalId: string }

export interface BudgetStore {
  status: 'loading' | 'needs-setup' | 'ready' | 'error'
  error: string | null
  todayLocal: LocalDate
  nowIso: IsoTimestamp
  profile: UserProfile | null
  state: BudgetState | null
  snapshot: BudgetSnapshot | null
  forecast: Forecast | null
  budgets: Budget[]
  goals: SavingsGoal[]
  recurring: RecurringCommitment[]
  /** Every pay cycle, oldest first. */
  cycles: PayCycle[]
  filters: TransactionFilters

  /** Reads the database and recalculates everything. Safe to call as often as you like. */
  load: () => Promise<void>
  completeSetup: (input: SetupInput) => Promise<void>
  saveTransaction: (transaction: Transaction) => Promise<void>
  deleteTransaction: (id: string) => Promise<void>
  saveBudget: (budget: Budget) => Promise<void>
  deleteBudget: (id: string) => Promise<void>
  saveGoal: (goal: SavingsGoal) => Promise<void>
  deleteGoal: (id: string) => Promise<void>
  /** Positive adds to a goal, negative withdraws. Throws if the money is not there. */
  addContribution: (goalId: string, amount: Sen) => Promise<void>
  /** A one-off bill. Bills from a RecurringCommitment are managed through that instead. */
  saveCommitment: (commitment: Commitment) => Promise<void>
  deleteCommitment: (id: string) => Promise<void>
  /** Records today's payment for an upcoming bill and marks it paid, together. */
  payCommitment: (id: string) => Promise<void>
  skipCommitment: (id: string) => Promise<void>
  saveRecurring: (recurring: RecurringCommitment) => Promise<void>
  deleteRecurring: (id: string) => Promise<void>
  startCycle: (input: StartCycleInput) => Promise<void>
  editCycle: (changes: { endDate: LocalDate; income: Sen }) => Promise<void>
  /** Sets money aside for 24 hours. Cannot be more than is available. */
  createHold: (input: { itemName: string; amount: Sen; category: string }) => Promise<void>
  /** Ends a hold: buy the item, skip it, or move the money into a goal. */
  resolveHold: (id: string, outcome: HoldOutcome) => Promise<void>
  setFilters: (changes: Partial<TransactionFilters>) => void
  clearFilters: () => void
}

/**
 * The database stays the source of truth. This store only holds a calculated copy for the
 * screen, and every change is written to the database first and then recalculated from it.
 * `now` is injectable so tests can control the clock.
 */
export function createBudgetStore(repo: BudgetRepository, now: () => Date = () => new Date()) {
  return create<BudgetStore>()((set, get) => {
    async function recompute(): Promise<void> {
      const profile = (await repo.getProfile()) ?? null
      const date = now()
      const nowIso = date.toISOString()
      const todayLocal = getTodayLocal(profile?.timezone ?? DEFAULT_TIMEZONE, date)

      // Make sure every active recurring bill has its due dates for this cycle. Safe to repeat.
      const cycleNow = await repo.getPayCycle(todayLocal)
      if (cycleNow !== undefined) {
        const [templates, bills] = await Promise.all([repo.getRecurringCommitments(), repo.getCommitments()])
        const changes = planRecurringSync(templates, bills, cycleNow)
        if (changes.upsert.length > 0 || changes.remove.length > 0) await repo.applyCommitmentChanges(changes)
      }

      const state = await repo.loadState(todayLocal)
      if (state === null) {
        set({
          status: 'needs-setup',
          error: null,
          todayLocal,
          nowIso,
          profile,
          state: null,
          snapshot: null,
          forecast: null,
          budgets: [],
          goals: [],
          recurring: [],
          cycles: [],
        })
        return
      }

      const [budgets, goals, recurring, cycles] = await Promise.all([
        repo.getBudgets(),
        repo.getGoals(),
        repo.getRecurringCommitments(),
        repo.getPayCycles(),
      ])
      const snapshot = calculateSnapshot(state, todayLocal, nowIso)
      const forecast = calculateForecast(state.transactions, snapshot, todayLocal)
      set({
        status: 'ready',
        error: null,
        todayLocal,
        nowIso,
        profile,
        state,
        snapshot,
        forecast,
        budgets,
        goals,
        recurring,
        cycles,
      })
    }

    return {
      status: 'loading',
      error: null,
      todayLocal: '',
      nowIso: '',
      profile: null,
      state: null,
      snapshot: null,
      forecast: null,
      budgets: [],
      goals: [],
      recurring: [],
      cycles: [],
      filters: EMPTY_FILTERS,

      load: async () => {
        try {
          await recompute()
        } catch (e) {
          set({ status: 'error', error: errorMessage(e) })
        }
      },

      completeSetup: async (input) => {
        // Validate everything first, so a bad value can never leave a half-finished setup behind.
        const profile = userProfileSchema.parse({
          currency: 'MYR',
          timezone: DEFAULT_TIMEZONE,
          ...(input.name ? { name: input.name } : {}),
        })
        const account = accountSchema.parse({
          id: MAIN_ACCOUNT_ID,
          name: 'Main',
          openingBalance: input.openingBalance,
          createdAt: now().toISOString(),
        })
        const cycle = payCycleSchema.parse({
          id: `cycle-${input.startDate}`,
          startDate: input.startDate,
          endDate: input.endDate,
          income: 0,
        })

        await repo.saveProfile(profile)
        await repo.saveAccount(account)
        await repo.savePayCycle(cycle)
        await recompute()
      },

      // Errors are deliberately not caught here: the form that called this shows them.
      saveTransaction: async (transaction) => {
        await repo.saveTransaction(transaction)
        await recompute()
      },

      deleteTransaction: async (id) => {
        await repo.deleteTransaction(id)
        await recompute()
      },

      saveBudget: async (budget) => {
        await repo.saveBudget(budget)
        await recompute()
      },

      deleteBudget: async (id) => {
        await repo.deleteBudget(id)
        await recompute()
      },

      saveGoal: async (goal) => {
        await repo.saveGoal(goal)
        await recompute()
      },

      deleteGoal: async (id) => {
        await repo.deleteGoal(id)
        await recompute()
      },

      addContribution: async (goalId, amount) => {
        // Read fresh numbers from the database, not from whatever the screen last showed.
        await recompute()
        const { snapshot, state, goals, todayLocal, nowIso } = get()
        if (snapshot === null || state === null) throw new Error('Finish the setup first.')
        if (!goals.some((g) => g.id === goalId)) throw new Error('That goal no longer exists.')

        if (amount > snapshot.availableBalance) {
          throw new Error(`Only ${formatMYR(Math.max(0, snapshot.availableBalance))} is available to save.`)
        }
        const savedInGoal = sum(
          state.contributions.filter((c) => c.goalId === goalId).map((c) => c.amount),
        )
        if (amount < 0 && -amount > savedInGoal) {
          throw new Error(`Only ${formatMYR(savedInGoal)} is saved in this goal.`)
        }

        await repo.saveContribution(
          contributionSchema.parse({
            id: crypto.randomUUID(),
            goalId,
            amount,
            date: todayLocal,
            createdAt: nowIso,
          }),
        )
        await recompute()
      },

      saveCommitment: async (commitment) => {
        await repo.saveCommitment(commitment)
        await recompute()
      },

      deleteCommitment: async (id) => {
        await repo.deleteCommitment(id)
        await recompute()
      },

      payCommitment: async (id) => {
        await recompute() // work from the database, not from what the screen last showed
        const { state, todayLocal, nowIso } = get()
        const bill = state?.commitments.find((c) => c.id === id)
        if (state === null || bill === undefined) throw new Error('That bill no longer exists.')
        if (bill.status !== 'upcoming') throw new Error(`That bill is already ${bill.status}.`)
        await repo.payCommitment(id, {
          id: crypto.randomUUID(),
          accountId: state.accounts[0].id,
          amount: bill.amount,
          type: 'expense',
          category: bill.category,
          description: bill.name,
          date: todayLocal,
          createdAt: nowIso,
          commitmentId: id,
        })
        await recompute()
      },

      skipCommitment: async (id) => {
        const bill = get().state?.commitments.find((c) => c.id === id)
        if (bill === undefined) throw new Error('That bill no longer exists.')
        if (bill.status !== 'upcoming') throw new Error(`That bill is already ${bill.status}.`)
        await repo.saveCommitment({ ...bill, status: 'skipped' })
        await recompute()
      },

      saveRecurring: async (recurring) => {
        await repo.saveRecurringCommitment(recurring)
        await recompute() // generates or updates its bills
      },

      deleteRecurring: async (id) => {
        await repo.deleteRecurringCommitment(id)
        await recompute()
      },

      startCycle: async (input) => {
        const { state, nowIso } = get()
        if (state === null) throw new Error('Finish the setup first.')
        const cycles = await repo.getPayCycles()
        const plan = planNewCycle(cycles, input)
        if (!plan.ok) throw new Error(plan.error)

        const latest = cycles.at(-1)
        const budgets =
          input.copyBudgets && latest !== undefined
            ? copyBudgets(await repo.getBudgets(), latest.id, plan.cycle.id)
            : []
        const income =
          input.income > 0
            ? {
                id: crypto.randomUUID(),
                accountId: state.accounts[0].id,
                amount: input.income,
                type: 'income' as const,
                category: 'Allowance',
                description: 'Allowance',
                date: input.startDate,
                createdAt: nowIso,
              }
            : undefined

        await repo.startCycle({
          cycle: { ...plan.cycle, income: input.income },
          ...(plan.previous ? { previous: plan.previous } : {}),
          ...(income ? { income } : {}),
          budgets,
        })
        await recompute()
      },

      editCycle: async (changes) => {
        const { state } = get()
        if (state === null) throw new Error('Finish the setup first.')
        const plan = planCycleEdit(await repo.getPayCycles(), state.payCycle, changes)
        if (!plan.ok) throw new Error(plan.error)
        await repo.savePayCycle(plan.cycle)
        await recompute()
      },

      createHold: async ({ itemName, amount, category }) => {
        await recompute()
        const { snapshot, nowIso } = get()
        if (snapshot === null) throw new Error('Finish the setup first.')
        if (amount > snapshot.availableBalance) {
          throw new Error(`Only ${formatMYR(Math.max(0, snapshot.availableBalance))} is available to set aside.`)
        }
        await repo.saveWishlistHold(
          buildHold({ id: crypto.randomUUID(), itemName, amount, category, nowIso }),
        )
        await recompute()
      },

      resolveHold: async (id, outcome) => {
        await recompute()
        const { state, snapshot, goals, todayLocal, nowIso } = get()
        if (state === null || snapshot === null) throw new Error('Finish the setup first.')
        const hold = state.wishlistHolds.find((h) => h.id === id)
        if (hold === undefined) throw new Error('That item is no longer in the vault.')
        if (hold.status !== 'holding') throw new Error(`That item is already ${hold.status.replace('_', ' ')}.`)

        const base = { ...hold }
        let resolved: WishlistHold
        let transaction: Transaction | undefined
        let contribution: SavingsContribution | undefined

        if (outcome.kind === 'purchased') {
          resolved = { ...base, status: 'purchased' }
          transaction = {
            id: crypto.randomUUID(),
            accountId: state.accounts[0].id,
            amount: hold.amount,
            type: 'expense',
            category: hold.category ?? 'Shopping',
            description: hold.itemName,
            date: todayLocal,
            createdAt: nowIso,
          }
        } else if (outcome.kind === 'skipped') {
          resolved = { ...base, status: 'skipped' }
        } else {
          if (!goals.some((g) => g.id === outcome.goalId)) throw new Error('That goal no longer exists.')
          // While the hold is active its money is already set aside, so releasing it frees exactly this amount.
          const stillHeld = Date.parse(hold.expiresAt) > Date.parse(nowIso) ? hold.amount : 0
          if (hold.amount > snapshot.availableBalance + stillHeld) {
            throw new Error(`Only ${formatMYR(Math.max(0, snapshot.availableBalance + stillHeld))} is available to save.`)
          }
          resolved = { ...base, status: 'skipped_to_goal', goalId: outcome.goalId }
          contribution = {
            id: crypto.randomUUID(),
            goalId: outcome.goalId,
            amount: hold.amount,
            date: todayLocal,
            createdAt: nowIso,
          }
        }

        await repo.resolveHold({
          hold: resolved,
          ...(transaction ? { transaction } : {}),
          ...(contribution ? { contribution } : {}),
        })
        await recompute()
      },

      setFilters: (changes) => set((s) => ({ filters: { ...s.filters, ...changes } })),
      clearFilters: () => set({ filters: EMPTY_FILTERS }),
    }
  })
}
