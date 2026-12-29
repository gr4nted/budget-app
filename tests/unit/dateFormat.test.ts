import { describe, it, expect } from 'vitest'
import { formatDayHeading, formatShortDate, getGreeting } from '../../src/utils/dates'

describe('formatShortDate', () => {
    it('formats day and month', () => {
        expect(formatShortDate('2026-12-21')).toBe('21 Dec')
        expect(formatShortDate('2027-01-09')).toBe('9 Jan')
    })
})

describe('formatDayHeading', () => {
    it('names today and yesterday', () => {
        expect(formatDayHeading('2026-12-21', '2026-12-21')).toBe('Today')
        expect(formatDayHeading('2026-12-20', '2026-12-21')).toBe('Yesterday')
    })

    it('names other days with the weekday', () => {
        expect(formatDayHeading('2026-12-19', '2026-12-21')).toBe('Sat 19 Dec')
    })

    it('works across a year boundary', () => {
        expect(formatDayHeading('2026-12-31', '2027-01-01')).toBe('Yesterday')
    })
})

describe('getGreeting', () => {
    const at = (iso: string) => getGreeting(new Date(iso), 'Asia/Kuala_Lumpur')

    it('uses the hour in Malaysia, not UTC', () => {
        expect(at('2026-12-20T16:00:00Z')).toBe('Good morning') // 00:00 MYT
        expect(at('2026-12-21T03:59:00Z')).toBe('Good morning') // 11:59 MYT
        expect(at('2026-12-21T04:00:00Z')).toBe('Good afternoon') // 12:00 MYT
        expect(at('2026-12-21T09:59:00Z')).toBe('Good afternoon') // 17:59 MYT
        expect(at('2026-12-21T10:00:00Z')).toBe('Good evening') // 18:00 MYT
    })
})