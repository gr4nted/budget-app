import type { Sen, Transaction } from '../types'

/** How a transaction changes the account balance. */
export function balanceEffect(tx: Transaction): Sen {
    return tx.type === 'expense' ? -tx.amount : tx.amount
}

/** How a transaction changes spending. Refunds reduce it, income is ignored. */
export function spendEffect(tx: Transaction): Sen {
    if (tx.type === 'expense') return tx.amount
    if (tx.type === 'refund') return -tx.amount
    return 0
}

/** Paying a commitment is already reserved money, so it is not discretionary. */
export function isDiscretionary(tx: Transaction): boolean {
    return tx.commitmentId === undefined
}

export function sum(values: number[]): number {
    return values.reduce((total, v) => total + v, 0)
}