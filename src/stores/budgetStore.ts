import { create } from 'zustand'
import { calculateSnapshot } from '../engine/calculateSnapshot'
import { calculateForecast, type Forecast } from '../engine/forecasting'
import type { BudgetRepository } from '../repositories/BudgetRepository'
import type {
    BudgetSnapshot,
    BudgetState,
    IsoTimestamp,
    LocalDate,
    Sen,
    Transaction,
    UserProfile,
} from '../types'
import { accountSchema, payCycleSchema, userProfileSchema } from '../types/schemas'
import { getTodayLocal } from '../utils/dates'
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

export interface BudgetStore {
    status: 'loading' | 'needs-setup' | 'ready' | 'error'
    error: string | null
    todayLocal: LocalDate
    nowIso: IsoTimestamp
    profile: UserProfile | null
    state: BudgetState | null
    snapshot: BudgetSnapshot | null
    forecast: Forecast | null
    filters: TransactionFilters

    /** Reads the database and recalculates everything. Safe to call as often as you like. */
    load: () => Promise<void>
    completeSetup: (input: SetupInput) => Promise<void>
    saveTransaction: (transaction: Transaction) => Promise<void>
    deleteTransaction: (id: string) => Promise<void>
    setFilters: (changes: Partial<TransactionFilters>) => void
    clearFilters: () => void
}

/**
 * The database stays the source of truth. This store only holds a calculated copy for the
 * screen, and every change is written to the database first and then recalculated from it.
 * `now` is injectable so tests can control the clock.
 */
export function createBudgetStore(repo: BudgetRepository, now: () => Date = () => new Date()) {
    return create<BudgetStore>()((set) => {
        async function recompute(): Promise<void> {
            const profile = (await repo.getProfile()) ?? null
            const date = now()
            const nowIso = date.toISOString()
            const todayLocal = getTodayLocal(profile?.timezone ?? DEFAULT_TIMEZONE, date)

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
                })
                return
            }

            const snapshot = calculateSnapshot(state, todayLocal, nowIso)
            const forecast = calculateForecast(state.transactions, snapshot, todayLocal)
            set({ status: 'ready', error: null, todayLocal, nowIso, profile, state, snapshot, forecast })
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

            setFilters: (changes) => set((s) => ({ filters: { ...s.filters, ...changes } })),
            clearFilters: () => set({ filters: EMPTY_FILTERS }),
        }
    })
}