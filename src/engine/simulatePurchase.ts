import type { BudgetSnapshot, Sen } from '../types'
import { assertPositiveSen } from '../utils/money'

export interface PurchaseSimulation {
    amount: Sen
    availableAfter: Sen
    /** What is left per remaining day if the purchase is made and the rest is spread evenly. */
    revisedDailyAllowance: Sen
    /** How much that per-day figure drops because of the purchase. */
    allowanceReduction: Sen
    remainingTodayAfter: Sen
    exceedsRemainingToday: boolean
    /** True when the purchase would dip into money reserved for commitments or holds. */
    consumesReservedFunds: boolean
    /** True when the purchase is bigger than the money actually in the account. */
    overdrawsBalance: boolean
}

function spreadPerDay(available: Sen, remainingDays: number): Sen {
    return Math.floor(Math.max(0, available) / remainingDays)
}

export function simulatePurchase(
    snapshot: BudgetSnapshot,
    amount: Sen,
): PurchaseSimulation {
    assertPositiveSen(amount)

    const availableAfter = snapshot.availableBalance - amount
    const revisedDailyAllowance = spreadPerDay(availableAfter, snapshot.remainingDays)
    const currentSpread = spreadPerDay(snapshot.availableBalance, snapshot.remainingDays)

    return {
        amount,
        availableAfter,
        revisedDailyAllowance,
        allowanceReduction: currentSpread - revisedDailyAllowance,
        remainingTodayAfter: snapshot.remainingToday - amount,
        exceedsRemainingToday: amount > snapshot.remainingToday,
        consumesReservedFunds: availableAfter < 0,
        overdrawsBalance: amount > snapshot.currentBalance,
    }
}