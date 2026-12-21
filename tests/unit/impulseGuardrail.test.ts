import { describe, it, expect } from 'vitest'
import { calculateSnapshot } from '../../src/engine/calculateSnapshot'
import { triggerImpulseGuardrail } from '../../src/engine/impulseGuardrail'
import { commitment, makeState, NOW, TODAY } from './helpers'

// available RM1,975, daily allowance RM100
const snapshot = () =>
    calculateSnapshot(
        makeState({ commitments: [commitment({ amount: 50_000 })] }),
        TODAY,
        NOW,
    )

describe('triggerImpulseGuardrail', () => {
    it('stays quiet for an ordinary purchase', () => {
        const r = triggerImpulseGuardrail(snapshot(), 'Lunch', 1_500, NOW)
        expect(r.triggered).toBe(false)
        expect(r.reasons).toEqual([])
        expect(r.holdDraft).toBeUndefined()
    })

    it('does not trigger exactly at the daily allowance multiple', () => {
        const r = triggerImpulseGuardrail(snapshot(), 'Shoes', 20_000, NOW) // exactly 2 x RM100
        expect(r.reasons).not.toContain('exceeds_daily_allowance_multiple')
    })

    it('triggers on a large purchase and drafts a 24-hour hold', () => {
        const r = triggerImpulseGuardrail(snapshot(), 'Headphones', 70_000, NOW)
        expect(r.triggered).toBe(true)
        expect(r.reasons).toEqual([
            'exceeds_percent_of_available',
            'exceeds_daily_allowance_multiple',
        ])
        expect(r.holdDraft).toEqual({
            itemName: 'Headphones',
            amount: 70_000,
            createdAt: NOW,
            expiresAt: '2026-12-22T04:00:00.000Z',
            status: 'holding',
        })
    })

    it('reports a shortfall when the purchase exceeds available money', () => {
        const r = triggerImpulseGuardrail(snapshot(), 'Laptop', 300_000, NOW)
        expect(r.reasons).toContain('consumes_reserved_funds')
    })

    it('respects custom thresholds', () => {
        const strict = { maxPercentOfAvailable: 5, maxAllowanceMultiple: 1 }
        const r = triggerImpulseGuardrail(snapshot(), 'Dinner', 15_000, NOW, strict)
        expect(r.triggered).toBe(true)
    })

    it('rejects invalid amounts', () => {
        expect(() => triggerImpulseGuardrail(snapshot(), 'x', 0, NOW)).toThrow(RangeError)
        expect(() => triggerImpulseGuardrail(snapshot(), 'x', 9.99, NOW)).toThrow(RangeError)
    })
})