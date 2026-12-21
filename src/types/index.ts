/** Integer sen. RM45.50 is 4550. Never a float. */
export type Sen = number
/** Local calendar date, 'YYYY-MM-DD', in the user's timezone. */
export type LocalDate = string
/** Full UTC timestamp, e.g. new Date().toISOString(). */
export type IsoTimestamp = string

export interface UserProfile {
    currency: 'MYR'
    timezone: string // 'Asia/Kuala_Lumpur'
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