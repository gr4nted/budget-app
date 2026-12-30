import type { BudgetDatabase } from '../database/db'
import {
  accountSchema,
  backupSchema,
  budgetSchema,
  commitmentSchema,
  contributionSchema,
  payCycleSchema,
  PROFILE_SETTING_KEY,
  recurringCommitmentSchema,
  savingsGoalSchema,
  transactionSchema,
  userProfileSchema,
  wishlistHoldSchema,
  type BackupFile,
} from '../types/schemas'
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
import type { BudgetRepository, ResolveHoldInput, StartCycleInput, TransactionFilter } from './BudgetRepository'

const SYNC_TABLES = new Set(['syncMeta', 'syncState'])
const PROFILE_KEY = PROFILE_SETTING_KEY

export class LocalBudgetRepository implements BudgetRepository {
  private readonly db: BudgetDatabase

  constructor(db: BudgetDatabase) {
    this.db = db
  }

  // Accounts

  getAccounts(): Promise<Account[]> {
    return this.db.accounts.toArray()
  }

  async saveAccount(account: Account): Promise<void> {
    await this.db.accounts.put(accountSchema.parse(account))
  }

  // Transactions

  async getTransactions(filter: TransactionFilter = {}): Promise<Transaction[]> {
    const rows = await this.db.transactions.orderBy('date').toArray()
    return rows
      .filter((t) => filter.from === undefined || t.date >= filter.from)
      .filter((t) => filter.to === undefined || t.date <= filter.to)
      .filter((t) => filter.category === undefined || t.category === filter.category)
  }

  async saveTransaction(transaction: Transaction): Promise<void> {
    await this.db.transactions.put(transactionSchema.parse(transaction))
  }

  async deleteTransaction(id: string): Promise<void> {
    await this.db.transactions.delete(id)
  }

  // Commitments

  getCommitments(): Promise<Commitment[]> {
    return this.db.commitments.toArray()
  }

  async saveCommitment(commitment: Commitment): Promise<void> {
    await this.db.commitments.put(commitmentSchema.parse(commitment))
  }

  async deleteCommitment(id: string): Promise<void> {
    await this.db.commitments.delete(id)
  }

  async applyCommitmentChanges(changes: { upsert: Commitment[]; remove: string[] }): Promise<void> {
    const upsert = changes.upsert.map((c) => commitmentSchema.parse(c)) // validate before writing
    await this.db.transaction('rw', this.db.commitments, async () => {
      await this.db.commitments.bulkDelete(changes.remove)
      await this.db.commitments.bulkPut(upsert)
    })
  }

  // Recurring commitments

  getRecurringCommitments(): Promise<RecurringCommitment[]> {
    return this.db.recurringCommitments.toArray()
  }

  async saveRecurringCommitment(recurring: RecurringCommitment): Promise<void> {
    await this.db.recurringCommitments.put(recurringCommitmentSchema.parse(recurring))
  }

  async deleteRecurringCommitment(id: string): Promise<void> {
    await this.db.transaction('rw', this.db.recurringCommitments, this.db.commitments, async () => {
      await this.db.commitments
        .filter((c) => c.recurringId === id && c.status === 'upcoming')
        .delete()
      await this.db.recurringCommitments.delete(id)
    })
  }

  async payCommitment(commitmentId: string, payment: Transaction): Promise<void> {
    const parsed = transactionSchema.parse({ ...payment, commitmentId })

    // One database transaction: if anything inside throws, every write inside is undone.
    await this.db.transaction('rw', this.db.commitments, this.db.transactions, async () => {
      const commitment = await this.db.commitments.get(commitmentId)
      if (!commitment) throw new Error(`Commitment ${commitmentId} not found`)
      if (commitment.status !== 'upcoming') {
        throw new Error(`Commitment ${commitmentId} is already ${commitment.status}`)
      }
      await this.db.transactions.put(parsed)
      await this.db.commitments.put({ ...commitment, status: 'paid' })
    })
  }

  // Wishlist holds

  getWishlistHolds(): Promise<WishlistHold[]> {
    return this.db.wishlistHolds.toArray()
  }

  async saveWishlistHold(hold: WishlistHold): Promise<void> {
    await this.db.wishlistHolds.put(wishlistHoldSchema.parse(hold))
  }

  async resolveHold(input: ResolveHoldInput): Promise<void> {
    const hold = wishlistHoldSchema.parse(input.hold)
    if (hold.status === 'holding') throw new Error('A resolved hold cannot still be holding')
    const transaction = input.transaction && transactionSchema.parse(input.transaction)
    const contribution = input.contribution && contributionSchema.parse(input.contribution)

    await this.db.transaction(
      'rw',
      this.db.wishlistHolds,
      this.db.transactions,
      this.db.savingsContributions,
      async () => {
        const existing = await this.db.wishlistHolds.get(hold.id)
        if (!existing) throw new Error(`Hold ${hold.id} not found`)
        if (existing.status !== 'holding') throw new Error(`Hold ${hold.id} is already ${existing.status}`)
        await this.db.wishlistHolds.put(hold)
        if (transaction) await this.db.transactions.put(transaction)
        if (contribution) await this.db.savingsContributions.put(contribution)
      },
    )
  }

  // Budgets

  getBudgets(): Promise<Budget[]> {
    return this.db.budgets.toArray()
  }

  async saveBudget(budget: Budget): Promise<void> {
    await this.db.budgets.put(budgetSchema.parse(budget))
  }

  async deleteBudget(id: string): Promise<void> {
    await this.db.budgets.delete(id)
  }

  // Savings goals

  getGoals(): Promise<SavingsGoal[]> {
    return this.db.savingsGoals.toArray()
  }

  async saveGoal(goal: SavingsGoal): Promise<void> {
    await this.db.savingsGoals.put(savingsGoalSchema.parse(goal))
  }

  async deleteGoal(id: string): Promise<void> {
    // Both deletes succeed together or neither happens, so money is never left allocated
    // to a goal that no longer exists.
    await this.db.transaction('rw', this.db.savingsGoals, this.db.savingsContributions, async () => {
      await this.db.savingsContributions.where('goalId').equals(id).delete()
      await this.db.savingsGoals.delete(id)
    })
  }

  getContributions(): Promise<SavingsContribution[]> {
    return this.db.savingsContributions.toArray()
  }

  async saveContribution(contribution: SavingsContribution): Promise<void> {
    await this.db.savingsContributions.put(contributionSchema.parse(contribution))
  }

  // Pay cycles

  async getPayCycle(todayLocal: LocalDate): Promise<PayCycle | undefined> {
    const cycles = await this.db.payCycles.orderBy('startDate').toArray()
    const current = cycles.find((c) => c.startDate <= todayLocal && todayLocal <= c.endDate)
    if (current) return current
    return cycles.filter((c) => c.startDate <= todayLocal).at(-1)
  }

  async savePayCycle(cycle: PayCycle): Promise<void> {
    await this.db.payCycles.put(payCycleSchema.parse(cycle))
  }

  getPayCycles(): Promise<PayCycle[]> {
    return this.db.payCycles.orderBy('startDate').toArray()
  }

  async startCycle(input: StartCycleInput): Promise<void> {
    // Validate everything first, then write it all in one step.
    const cycle = payCycleSchema.parse(input.cycle)
    const previous = input.previous && payCycleSchema.parse(input.previous)
    const income = input.income && transactionSchema.parse(input.income)
    const budgets = input.budgets.map((b) => budgetSchema.parse(b))

    await this.db.transaction('rw', this.db.payCycles, this.db.transactions, this.db.budgets, async () => {
      if (previous) await this.db.payCycles.put(previous)
      await this.db.payCycles.put(cycle)
      if (income) await this.db.transactions.put(income)
      await this.db.budgets.bulkPut(budgets)
    })
  }

  // Profile

  async getProfile(): Promise<UserProfile | undefined> {
    const row = await this.db.settings.get(PROFILE_KEY)
    return row === undefined ? undefined : userProfileSchema.parse(row.value)
  }

  async saveProfile(profile: UserProfile): Promise<void> {
    await this.db.settings.put({ key: PROFILE_KEY, value: userProfileSchema.parse(profile) })
  }

  // Engine input

  async loadState(todayLocal: LocalDate): Promise<BudgetState | null> {
    const [accounts, transactions, commitments, wishlistHolds, contributions, payCycle] =
      await Promise.all([
        this.getAccounts(),
        this.getTransactions(),
        this.getCommitments(),
        this.getWishlistHolds(),
        this.getContributions(),
        this.getPayCycle(todayLocal),
      ])
    if (payCycle === undefined) return null
    return { accounts, transactions, commitments, wishlistHolds, contributions, payCycle }
  }

  // Backup

  exportBackup(nowIso: IsoTimestamp): Promise<BackupFile> {
    // A read-only database transaction gives one consistent snapshot across all tables.
    return this.db.transaction('r', this.db.tables, async () => ({
      app: 'budget-app' as const,
      version: 1 as const,
      exportedAt: nowIso,
      data: {
        accounts: await this.db.accounts.toArray(),
        transactions: await this.db.transactions.toArray(),
        commitments: await this.db.commitments.toArray(),
        wishlistHolds: await this.db.wishlistHolds.toArray(),
        budgets: await this.db.budgets.toArray(),
        payCycles: await this.db.payCycles.toArray(),
        settings: await this.db.settings.toArray(),
        savingsGoals: await this.db.savingsGoals.toArray(),
        savingsContributions: await this.db.savingsContributions.toArray(),
        recurringCommitments: await this.db.recurringCommitments.toArray(),
      },
    }))
  }

  async importBackup(raw: unknown): Promise<void> {
    // Validate everything BEFORE deleting anything, so a bad file can never wipe good data.
    const { data } = backupSchema.parse(raw)

    await this.db.transaction('rw', this.db.tables, async () => {
      // Sync bookkeeping is kept: a restore then counts as an edit of every record, and anything the
      // backup lacks counts as a deletion, so both reach the cloud and the other devices.
      await Promise.all(
        this.db.tables.filter((table) => !SYNC_TABLES.has(table.name)).map((table) => table.clear()),
      )
      await this.db.accounts.bulkPut(data.accounts)
      await this.db.transactions.bulkPut(data.transactions)
      await this.db.commitments.bulkPut(data.commitments)
      await this.db.wishlistHolds.bulkPut(data.wishlistHolds)
      await this.db.budgets.bulkPut(data.budgets)
      await this.db.payCycles.bulkPut(data.payCycles)
      await this.db.settings.bulkPut(data.settings)
      await this.db.savingsGoals.bulkPut(data.savingsGoals)
      await this.db.savingsContributions.bulkPut(data.savingsContributions)
      await this.db.recurringCommitments.bulkPut(data.recurringCommitments)
    })
  }
}
