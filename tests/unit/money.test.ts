import { describe, it, expect } from 'vitest'
import { formatMYR } from '../../src/utils/money'

describe('formatMYR', () => {
    it('formats integer sen as ringgit', () => {
        expect(formatMYR(4550)).toBe('RM45.50')
        expect(formatMYR(250000)).toBe('RM2,500.00')
        expect(formatMYR(0)).toBe('RM0.00')
    })

    it('handles negatives', () => {
        expect(formatMYR(-1250)).toBe('-RM12.50')
    })
})