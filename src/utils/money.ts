import type { Sen } from '../types'

/** Display only. Never do arithmetic on the formatted string. */
export function formatMYR(sen: Sen): string {
    const sign = sen < 0 ? '-' : ''
    const ringgit = (Math.abs(sen) / 100).toLocaleString('en-MY', {
        minimumFractionDigits: 2,
        maximumFractionDigits: 2,
    })
    return `${sign}RM${ringgit}`
}

/** Guards the engine against floats, zero, negatives and NaN. */
export function assertPositiveSen(value: number, label = 'amount'): void {
    if (!Number.isInteger(value) || value <= 0) {
        throw new RangeError(`${label} must be a positive integer number of sen`)
    }
}

/**
 * Turns what a person types ("12.5", "RM 1,200.50", "7") into integer sen.
 * Works on the digits directly, so there is no floating-point rounding.
 * Returns null for anything that is not a plain amount.
 */
export function parseRinggitToSen(input: string): Sen | null {
    const cleaned = input.replace(/rm/gi, '').replace(/[,\s]/g, '')
    const match = /^(\d+)(?:\.(\d{1,2}))?$/.exec(cleaned)
    if (match === null) return null
    const [, whole, fraction = ''] = match
    const sen = Number(whole) * 100 + Number(fraction.padEnd(2, '0'))
    return Number.isSafeInteger(sen) ? sen : null
}

/** The reverse, for filling an edit form: 4550 becomes "45.50". */
export function senToInputValue(sen: Sen): string {
    return `${Math.trunc(sen / 100)}.${String(sen % 100).padStart(2, '0')}`
}