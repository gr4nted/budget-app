import { calculateSnapshot } from '../engine/calculateSnapshot'
import type { BudgetRepository } from '../repositories/BudgetRepository'
import type { BudgetSnapshot, IsoTimestamp, LocalDate, Transaction } from '../types'

/** Reads the stored data and runs the engine on it. Null until a pay cycle exists. */
export async function getSnapshot(
  repo: BudgetRepository,
  todayLocal: LocalDate,
  nowIso: IsoTimestamp,
): Promise<BudgetSnapshot | null> {
  const state = await repo.loadState(todayLocal)
  return state === null ? null : calculateSnapshot(state, todayLocal, nowIso)
}

/** Validate, save, then recalculate: the flow from the roadmap's Phase 3 diagram. */
export async function addTransaction(
  repo: BudgetRepository,
  transaction: Transaction,
  todayLocal: LocalDate,
  nowIso: IsoTimestamp,
): Promise<BudgetSnapshot | null> {
  await repo.saveTransaction(transaction)
  return getSnapshot(repo, todayLocal, nowIso)
}

/** Wipes everything by importing an empty backup, which already runs as one all-or-nothing step. */
export async function eraseAllData(repo: BudgetRepository, nowIso: IsoTimestamp): Promise<void> {
  await repo.importBackup({
    app: 'budget-app',
    version: 1,
    exportedAt: nowIso,
    data: {
      accounts: [],
      transactions: [],
      commitments: [],
      wishlistHolds: [],
      budgets: [],
      payCycles: [],
      settings: [],
      savingsGoals: [],
      savingsContributions: [],
      recurringCommitments: [],
    },
  })
}
