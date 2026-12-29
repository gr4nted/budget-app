import { describe, expect, it } from 'vitest'
import { addDays, addMonths, daysBetween, getTodayLocal } from '../../src/utils/dates'

describe('which day it is in Malaysia', () => {
  it('rolls over at midnight Kuala Lumpur, which is 16:00 UTC', () => {
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2026-12-21T15:59:59.000Z'))).toBe('2026-12-21')
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2026-12-21T16:00:00.000Z'))).toBe('2026-12-22')
  })

  it('rolls over the year and the leap day', () => {
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2026-12-31T16:00:00.000Z'))).toBe('2027-01-01')
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2028-02-28T16:00:00.000Z'))).toBe('2028-02-29')
    expect(getTodayLocal('Asia/Kuala_Lumpur', new Date('2028-02-29T16:00:00.000Z'))).toBe('2028-03-01')
  })

  it('follows another timezone when the profile says so', () => {
    // 2026-12-21 20:00 UTC is already the 22nd in Kuala Lumpur but still the 21st in London.
    const instant = new Date('2026-12-21T20:00:00.000Z')
    expect(getTodayLocal('Asia/Kuala_Lumpur', instant)).toBe('2026-12-22')
    expect(getTodayLocal('Europe/London', instant)).toBe('2026-12-21')
  })
})

describe('calendar maths', () => {
  it('counts across a leap year', () => {
    expect(addDays('2028-02-28', 1)).toBe('2028-02-29')
    expect(addDays('2028-02-29', 1)).toBe('2028-03-01')
    expect(daysBetween('2028-02-29', '2029-02-28')).toBe(365)
    expect(daysBetween('2027-12-31', '2028-12-31')).toBe(366)
  })

  it('clamps month ends and does not drift', () => {
    expect(addMonths('2026-01-31', 1)).toBe('2026-02-28')
    expect(addMonths('2026-01-31', 2)).toBe('2026-03-31')
    expect(addMonths('2028-02-29', 12)).toBe('2029-02-28')
    expect(addMonths('2026-12-15', 1)).toBe('2027-01-15')
    expect(addMonths('2026-01-15', -1)).toBe('2025-12-15')
  })

  it('is not thrown off by daylight saving, which Malaysia does not have but other profiles might', () => {
    // US clocks go forward on 2026-03-08 and back on 2026-11-01: those days are 23 and 25 hours long.
    expect(daysBetween('2026-03-07', '2026-03-09')).toBe(2)
    expect(daysBetween('2026-10-31', '2026-11-02')).toBe(2)
    expect(addDays('2026-03-07', 1)).toBe('2026-03-08')
    expect(addDays('2026-03-08', 1)).toBe('2026-03-09')
    expect(addDays('2026-11-01', 1)).toBe('2026-11-02')
    expect(getTodayLocal('America/New_York', new Date('2026-03-08T04:59:00.000Z'))).toBe('2026-03-07')
    expect(getTodayLocal('America/New_York', new Date('2026-03-08T06:59:00.000Z'))).toBe('2026-03-08')
  })
})
