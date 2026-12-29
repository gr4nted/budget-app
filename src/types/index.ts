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
  /** Set when this bill was generated from a RecurringCommitment. */
  recurringId?: string
}

export type Frequency = 'weekly' | 'fortnightly' | 'monthly' | 'yearly'

/**
 * A bill that repeats, such as rent or a phone plan. It is a template: each due date becomes
 * its own Commitment, which is what the engine reserves money for and what you pay.
 */
export interface RecurringCommitment {
  id: string
  name: string
  amount: Sen
  category: string
  frequency: Frequency
  startDate: LocalDate // the first due date; later ones are counted from here
  active: boolean
  createdAt: IsoTimestamp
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
  /** `skipped` means decided not to buy; `skipped_to_goal` means the money went into a goal. */
  status: 'holding' | 'purchased' | 'skipped' | 'skipped_to_goal'
  goalId?: string
  /** The spending category if the item is bought. Defaults to Shopping. */
  category?: string
}

export interface SavingsGoal {
  id: string
  name: string
  targetAmount: Sen
  targetDate?: LocalDate
  createdAt: IsoTimestamp
}

/** Money moved into (positive) or back out of (negative) a goal. It stays in the account. */
export interface SavingsContribution {
  id: string
  goalId: string
  amount: Sen // non-zero; negative means a withdrawal
  date: LocalDate
  createdAt: IsoTimestamp
}

/** Everything the engine needs, handed to it by the caller. The engine never reads a database. */
export interface BudgetState {
  accounts: Account[]
  transactions: Transaction[]
  commitments: Commitment[]
  wishlistHolds: WishlistHold[]
  contributions: SavingsContribution[]
  payCycle: PayCycle
}

export interface BudgetSnapshot {
  currentBalance: Sen
  reservedAmount: Sen
  heldAmount: Sen // active 24-hour wishlist holds
  savedAmount: Sen // money set aside in savings goals
  availableBalance: Sen
  remainingDays: number
  dailyAllowance: Sen // target allowance at the start of today
  spentToday: Sen // discretionary spending logged on todayLocal
  remainingToday: Sen // dailyAllowance - spentToday
  totalSpent: Sen // all spending in the current cycle up to today
}
