/** Integer sen. RM45.50 is 4550. Never a float. */
export type Sen = number
/** Local calendar date, 'YYYY-MM-DD', in the user's timezone. */
export type LocalDate = string
/** Full UTC timestamp, e.g. new Date().toISOString(). */
export type IsoTimestamp = string

export interface UserProfile {
    currency: 'MYR'
    timezone: string // 'Asia/Kuala_Lumpur'
    name?: string
}

export interface Account {
    id: string
    name: string
    openingBalance: Sen
    createdAt: IsoTimestamp
}

export interface Transaction {
    id: string
    accountId: string
    amount: Sen // always positive; `type` gives the direction
    type: 'income' | 'expense' | 'refund'
    category: string
    description: string
    date: LocalDate
    createdAt: IsoTimestamp
    /** Set when this expense pays a Commitment. Such payments are not discretionary spending. */
    commitmentId?: string
}

export interface Commitment {
    id: string
    name: string
    amount: Sen
    dueDate: LocalDate
    category: string
    status: 'upcoming' | 'paid' | 'skipped'
}

export interface Budget {
    id: string
    category: string
    limit: Sen
    payCycleId: string
}

/** Start and end are chosen by the user each cycle, which suits allowance-style income. */
export interface PayCycle {
    id: string
    startDate: LocalDate
    endDate: LocalDate // inclusive
    income: Sen // expected income for this cycle
}

export interface WishlistHold {
    id: string
    itemName: string
    amount: Sen
    createdAt: IsoTimestamp
    expiresAt: IsoTimestamp // createdAt + 24h
    status: 'holding' | 'purchased' | 'skipped_to_goal'
    goalId?: string
}

/** Everything the engine needs, handed to it by the caller. The engine never reads a database. */
export interface BudgetState {
    accounts: Account[]
    transactions: Transaction[]
    commitments: Commitment[]
    wishlistHolds: WishlistHold[]
    payCycle: PayCycle
}

export interface BudgetSnapshot {
    currentBalance: Sen
    reservedAmount: Sen
    heldAmount: Sen // active 24-hour wishlist holds
    availableBalance: Sen
    remainingDays: number
    dailyAllowance: Sen // target allowance at the start of today
    spentToday: Sen // discretionary spending logged on todayLocal
    remainingToday: Sen // dailyAllowance - spentToday
    totalSpent: Sen // all spending in the current cycle up to today
}