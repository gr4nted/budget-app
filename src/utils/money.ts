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