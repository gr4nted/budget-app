import type { BudgetState, Commitment, Transaction, WishlistHold } from '../../src/types'

export const TODAY = '2026-12-21' // a Monday
export const NOW = '2026-12-21T04:00:00.000Z' // noon in Malaysia

let counter = 0
const nextId = (prefix: string) => `${prefix}-${++counter}`

/** One account with RM2,500, and a cycle with exactly 20 days left (today to 9 Jan inclusive). */
export function makeState(overrides: Partial<BudgetState> = {}): BudgetState {
    return {
        accounts: [
            { id: 'a1', name: 'Main', openingBalance: 250_000, createdAt: '2026-12-01T00:00:00.000Z' },
        ],
        transactions: [],
        commitments: [],
        wishlistHolds: [],
        payCycle: { id: 'c1', startDate: '2026-12-10', endDate: '2027-01-09', income: 0 },
        ...overrides,
    }
}

export function tx(
    o: Pick<Transaction, 'type' | 'amount' | 'date'> & Partial<Transaction>,
): Transaction {
    return {
        id: nextId('tx'),
        accountId: 'a1',
        category: 'Food',
        description: '',
        createdAt: '2026-12-01T00:00:00.000Z',
        ...o,
    }
}

export function commitment(o: Partial<Commitment> & Pick<Commitment, 'amount'>): Commitment {
    return {
        id: nextId('cm'),
        name: 'Rent',
        dueDate: '2026-12-25',
        category: 'Bills',
        status: 'upcoming',
        ...o,
    }
}

export function hold(o: Partial<WishlistHold> & Pick<WishlistHold, 'amount'>): WishlistHold {
    return {
        id: nextId('wh'),
        itemName: 'Headphones',
        createdAt: '2026-12-21T02:00:00.000Z',
        expiresAt: '2026-12-22T02:00:00.000Z',
        status: 'holding',
        ...o,
    }
}