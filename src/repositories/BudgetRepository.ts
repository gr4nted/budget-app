import type { BackupFile } from '../types/schemas'
import type {
  Account,
  Budget,
  BudgetState,
  Commitment,
  IsoTimestamp,
  LocalDate,
  PayCycle,
  RecurringCommitment,
  SavingsContribution,
  SavingsGoal,
  Transaction,
  UserProfile,
  WishlistHold,
} from '../types'

/** Everything that happens when a new pay cycle starts, applied together or not at all. */
export interface StartCycleInput {
  cycle: PayCycle
  /** The cycle that was still running, now ending the day before `cycle` starts. */
  previous?: PayCycle
  /** The allowance or pay received, recorded as income on the first day. */
  income?: Transaction
  /** Budgets carried over from the last cycle. */
  budgets: Budget[]
}

/** How a cool-off hold ends. The hold and its money movement are written together. */
export interface ResolveHoldInput {
  /** The hold with its final status (and goalId, if the money went to a goal). */
  hold: WishlistHold
  /** The expense to record when the item is bought. */
  transaction?: Transaction
  /** The savings contribution to record when the money goes to a goal. */
  contribution?: SavingsContribution
}

export interface TransactionFilter {
  from?: LocalDate // inclusive
  to?: LocalDate // inclusive
  category?: string
}

/**
 * The only way the rest of the app talks to storage. Today the implementation is IndexedDB;
 * later a Supabase version can sit behind the same interface without touching the engine or UI.
 *
 * Every `save` validates its input first and throws a ZodError if it is invalid.
 */
export interface BudgetRepository {
  getAccounts(): Promise<Account[]>
  saveAccount(account: Account): Promise<void>

  /** Oldest first. */
  getTransactions(filter?: TransactionFilter): Promise<Transaction[]>
  saveTransaction(transaction: Transaction): Promise<void>
  deleteTransaction(id: string): Promise<void>

  getCommitments(): Promise<Commitment[]>
  saveCommitment(commitment: Commitment): Promise<void>
  deleteCommitment(id: string): Promise<void>
  /** Records the payment and marks the commitment paid, all or nothing. */
  payCommitment(commitmentId: string, payment: Transaction): Promise<void>
  /** Adds or updates some commitments and removes others, as one step. */
  applyCommitmentChanges(changes: { upsert: Commitment[]; remove: string[] }): Promise<void>

  getRecurringCommitments(): Promise<RecurringCommitment[]>
  saveRecurringCommitment(recurring: RecurringCommitment): Promise<void>
  /** Removes the template and its unpaid bills together. Paid bills stay as history. */
  deleteRecurringCommitment(id: string): Promise<void>

  getWishlistHolds(): Promise<WishlistHold[]>
  saveWishlistHold(hold: WishlistHold): Promise<void>
  /** Ends a hold that is still `holding`, together with the expense or contribution it causes. */
  resolveHold(input: ResolveHoldInput): Promise<void>

  getBudgets(): Promise<Budget[]>
  saveBudget(budget: Budget): Promise<void>
  deleteBudget(id: string): Promise<void>

  getGoals(): Promise<SavingsGoal[]>
  saveGoal(goal: SavingsGoal): Promise<void>
  /** Removes the goal and all its contributions together, which frees the saved money. */
  deleteGoal(id: string): Promise<void>
  getContributions(): Promise<SavingsContribution[]>
  saveContribution(contribution: SavingsContribution): Promise<void>

  /** The cycle containing `todayLocal`, otherwise the most recent one that has started. */
  getPayCycle(todayLocal: LocalDate): Promise<PayCycle | undefined>
  savePayCycle(cycle: PayCycle): Promise<void>
  /** Every cycle, oldest first. */
  getPayCycles(): Promise<PayCycle[]>
  startCycle(input: StartCycleInput): Promise<void>

  getProfile(): Promise<UserProfile | undefined>
  saveProfile(profile: UserProfile): Promise<void>

  /** Everything the engine needs, or null if no pay cycle has been set up yet. */
  loadState(todayLocal: LocalDate): Promise<BudgetState | null>

  exportBackup(nowIso: IsoTimestamp): Promise<BackupFile>
  /** Replaces ALL existing data. The file is fully validated before anything is touched. */
  importBackup(raw: unknown): Promise<void>
}
