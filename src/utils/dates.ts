import type { LocalDate } from '../types'

const MS_PER_DAY = 86_400_000

/** The only place that reads the clock. The engine receives the result as an argument. */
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

/** 'YYYY-MM-DD' to a UTC-midnight timestamp. Pure: no clock, no local timezone. */
function toUtcMs(date: LocalDate): number {
    const [y, m, d] = date.split('-').map(Number)
    return Date.UTC(y, m - 1, d)
}

/** Whole days from `from` to `to`. Positive when `to` is later. */
export function daysBetween(from: LocalDate, to: LocalDate): number {
    return Math.round((toUtcMs(to) - toUtcMs(from)) / MS_PER_DAY)
}

export function addDays(date: LocalDate, days: number): LocalDate {
    return new Date(toUtcMs(date) + days * MS_PER_DAY).toISOString().slice(0, 10)
}

export function isWeekend(date: LocalDate): boolean {
    const day = new Date(toUtcMs(date)).getUTCDay() // 0 = Sunday, 6 = Saturday
    return day === 0 || day === 6
}

const WEEKDAYS = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat']
const MONTHS = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']

function dateParts(date: LocalDate) {
    const [y, m, d] = date.split('-').map(Number)
    return {
        day: d,
        month: MONTHS[m - 1],
        weekday: WEEKDAYS[new Date(Date.UTC(y, m - 1, d)).getUTCDay()],
    }
}

/** '2026-12-21' becomes '21 Dec'. */
export function formatShortDate(date: LocalDate): string {
    const { day, month } = dateParts(date)
    return `${day} ${month}`
}

/** 'Today', 'Yesterday', or e.g. 'Sun 20 Dec'. */
export function formatDayHeading(date: LocalDate, todayLocal: LocalDate): string {
    if (date === todayLocal) return 'Today'
    if (date === addDays(todayLocal, -1)) return 'Yesterday'
    const { weekday, day, month } = dateParts(date)
    return `${weekday} ${day} ${month}`
}

/** Based on the hour in the user's timezone, not the device's. */
export function getGreeting(now: Date, timeZone = 'Asia/Kuala_Lumpur'): string {
    const hour = Number(
        new Intl.DateTimeFormat('en-US', { timeZone, hour: 'numeric', hourCycle: 'h23' }).format(now),
    )
    if (hour < 12) return 'Good morning'
    if (hour < 18) return 'Good afternoon'
    return 'Good evening'
}