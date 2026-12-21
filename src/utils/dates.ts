import type { LocalDate } from '../types'

/** The only place `new Date()` is allowed. The engine receives the result as an argument. */
export function getTodayLocal(
    timeZone = 'Asia/Kuala_Lumpur',
    now: Date = new Date(),
): LocalDate {
    const parts = new Intl.DateTimeFormat('en-US', {
        timeZone,
        year: 'numeric',
        month: '2-digit',
        day: '2-digit',
    }).formatToParts(now)

    const get = (type: Intl.DateTimeFormatPartTypes) =>
        parts.find((p) => p.type === type)!.value

    return `${get('year')}-${get('month')}-${get('day')}`
}