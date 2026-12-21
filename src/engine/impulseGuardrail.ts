import type { BudgetSnapshot, IsoTimestamp, Sen, WishlistHold } from '../types'
import { assertPositiveSen } from '../utils/money'

export type GuardrailReason =
    | 'exceeds_percent_of_available'
    | 'exceeds_daily_allowance_multiple'
    | 'consumes_reserved_funds'

export interface GuardrailConfig {
    /** Trigger when the purchase is more than this percentage of available money. */
    maxPercentOfAvailable: number
    /** Trigger when the purchase is more than this many days of allowance. */
    maxAllowanceMultiple: number
}

export const DEFAULT_GUARDRAIL_CONFIG: GuardrailConfig = {
    maxPercentOfAvailable: 30,
    maxAllowanceMultiple: 2,
}

export interface GuardrailResult {
    triggered: boolean
    reasons: GuardrailReason[]
    /** A suggested 24-hour hold. The caller adds an `id` before saving it. */
    holdDraft?: Omit<WishlistHold, 'id'>
}

const HOLD_DURATION_MS = 24 * 60 * 60 * 1000

/**
 * Informs; never blocks. If it triggers, the caller may offer the user a 24-hour hold.
 * Category-budget and "unusually large for you" rules need history, so they come later.
 */
export function triggerImpulseGuardrail(
    snapshot: BudgetSnapshot,
    itemName: string,
    amount: Sen,
    nowIso: IsoTimestamp,
    config: GuardrailConfig = DEFAULT_GUARDRAIL_CONFIG,
): GuardrailResult {
    assertPositiveSen(amount)

    const reasons: GuardrailReason[] = []
    const { availableBalance, dailyAllowance } = snapshot

    // Integer maths only: amount/available > pct/100  becomes  amount*100 > available*pct
    if (
        availableBalance > 0 &&
        amount * 100 > availableBalance * config.maxPercentOfAvailable
    ) {
        reasons.push('exceeds_percent_of_available')
    }

    if (amount > dailyAllowance * config.maxAllowanceMultiple) {
        reasons.push('exceeds_daily_allowance_multiple')
    }

    if (amount > availableBalance) {
        reasons.push('consumes_reserved_funds')
    }

    if (reasons.length === 0) {
        return { triggered: false, reasons }
    }

    const expiresAt = new Date(Date.parse(nowIso) + HOLD_DURATION_MS).toISOString()
    return {
        triggered: true,
        reasons,
        holdDraft: {
            itemName,
            amount,
            createdAt: nowIso,
            expiresAt,
            status: 'holding',
        },
    }
}