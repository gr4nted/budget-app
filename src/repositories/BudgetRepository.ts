import type { BackupFile } from '../types/schemas'
import type {
    Account,
    Budget,
    BudgetState,
    Commitment,
    IsoTimestamp,
    LocalDate,
    PayCycle,
    Transaction,
    UserProfile,
    WishlistHold,
} from '../types'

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
    /** Records the payment and marks the commitment paid, all or nothing. */
    payCommitment(commitmentId: string, payment: Transaction): Promise<void>

    getWishlistHolds(): Promise<WishlistHold[]>
    saveWishlistHold(hold: WishlistHold): Promise<void>

    getBudgets(): Promise<Budget[]>
    saveBudget(budget: Budget): Promise<void>

    /** The cycle containing `todayLocal`, otherwise the most recent one that has started. */
    getPayCycle(todayLocal: LocalDate): Promise<PayCycle | undefined>
    savePayCycle(cycle: PayCycle): Promise<void>

    getProfile(): Promise<UserProfile | undefined>
    saveProfile(profile: UserProfile): Promise<void>

    /** Everything the engine needs, or null if no pay cycle has been set up yet. */
    loadState(todayLocal: LocalDate): Promise<BudgetState | null>

    exportBackup(nowIso: IsoTimestamp): Promise<BackupFile>
    /** Replaces ALL existing data. The file is fully validated before anything is touched. */
    importBackup(raw: unknown): Promise<void>
}