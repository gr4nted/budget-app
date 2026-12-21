import { describe, it, expect } from 'vitest'
import { addDays, daysBetween, isWeekend } from '../../src/utils/dates'

describe('date maths', () => {
    it('counts days across month and year boundaries', () => {
        expect(daysBetween('2026-12-21', '2027-01-09')).toBe(19)
        expect(daysBetween('2026-12-21', '2026-12-21')).toBe(0)
        expect(daysBetween('2026-12-21', '2026-12-20')).toBe(-1)
    })

    it('handles leap days', () => {
        expect(daysBetween('2028-02-28', '2028-03-01')).toBe(2)
        expect(addDays('2028-02-28', 1)).toBe('2028-02-29')
    })

    it('adds and subtracts days', () => {
        expect(addDays('2026-12-31', 1)).toBe('2027-01-01')
        expect(addDays('2026-12-21', -7)).toBe('2026-12-14')
    })

    it('knows weekends', () => {
        expect(isWeekend('2026-12-19')).toBe(true) // Saturday
        expect(isWeekend('2026-12-20')).toBe(true) // Sunday
        expect(isWeekend('2026-12-21')).toBe(false) // Monday
    })
})