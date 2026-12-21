import { describe, it, expect } from 'vitest'
import {
    backupSchema,
    payCycleSchema,
    transactionSchema,
    wishlistHoldSchema,
} from '../../src/types/schemas'
import { hold, tx } from './helpers'

const good = () => tx({ type: 'expense', amount: 1_500, date: '2026-12-21' })

describe('transactionSchema', () => {
    it('accepts a valid transaction', () => {
        expect(transactionSchema.safeParse(good()).success).toBe(true)
    })

    it.each([
        ['a float amount', { amount: 12.5 }],
        ['a zero amount', { amount: 0 }],
        ['a negative amount', { amount: -100 }],
        ['an unknown type', { type: 'transfer' }],
        ['a malformed date', { date: '21/12/2026' }],
        ['an impossible date', { date: '2026-02-30' }],
        ['an empty category', { category: '' }],
        ['a non-UTC timestamp', { createdAt: 'yesterday' }],
    ])('rejects %s', (_label, change) => {
        expect(transactionSchema.safeParse({ ...good(), ...change }).success).toBe(false)
    })

    it('only lets an expense pay a commitment', () => {
        const income = { ...good(), type: 'income', commitmentId: 'cm-1' }
        expect(transactionSchema.safeParse(income).success).toBe(false)
    })
})

describe('payCycleSchema', () => {
    it('rejects an end date before the start date', () => {
        const cycle = { id: 'c', startDate: '2026-12-10', endDate: '2026-12-09', income: 0 }
        expect(payCycleSchema.safeParse(cycle).success).toBe(false)
    })

    it('accepts a one-day cycle', () => {
        const cycle = { id: 'c', startDate: '2026-12-10', endDate: '2026-12-10', income: 0 }
        expect(payCycleSchema.safeParse(cycle).success).toBe(true)
    })
})

describe('wishlistHoldSchema', () => {
    it('rejects a hold that expires before it was created', () => {
        const bad = hold({ amount: 1_000, expiresAt: '2026-12-21T01:00:00.000Z' })
        expect(wishlistHoldSchema.safeParse(bad).success).toBe(false)
    })
})

describe('backupSchema', () => {
    it('rejects a file from another app', () => {
        expect(backupSchema.safeParse({ app: 'other', version: 1 }).success).toBe(false)
    })
})