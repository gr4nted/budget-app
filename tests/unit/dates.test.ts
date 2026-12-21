import { describe, it, expect } from 'vitest'
import { getTodayLocal } from '../../src/utils/dates'

describe('getTodayLocal', () => {
    it('rolls to the next day after 4pm UTC, which is midnight in Malaysia', () => {
        // 17:30 UTC on 20 Dec is 01:30 MYT on 21 Dec
        const now = new Date('2026-12-20T17:30:00Z')
        expect(getTodayLocal('Asia/Kuala_Lumpur', now)).toBe('2026-12-21')
    })

    it('stays on the same day just before local midnight', () => {
        // 15:59 UTC is 23:59 MYT, still 20 Dec
        const now = new Date('2026-12-20T15:59:00Z')
        expect(getTodayLocal('Asia/Kuala_Lumpur', now)).toBe('2026-12-20')
    })
})