import type { LocalDate, PayCycle, Sen, Transaction } from '../types'
import { addDays, addMonths, daysBetween, startOfMonth, startOfWeek } from '../utils/dates'
import type { CategorySpend } from './categoryBreakdown'
import { isDiscretionary, spendEffect } from './transactionMath'

/**
 * Everything on the analytics screen comes from here. Spending is net of refunds. Bill payments
 * are left out unless the caller asks for them, which matches the forecast and the insights.
 * Transactions dated after `todayLocal` are never counted.
 */

function countsAsSpending(tx: Transaction, includeBills: boolean): boolean {
  return includeBills || isDiscretionary(tx)
}

export interface DayPoint {
  date: LocalDate
  spent: Sen
  income: Sen
}

/** One point per day from `from` to `to` inclusive, quiet days filled with 0. */
export function dailyPoints(
  transactions: Transaction[],
  from: LocalDate,
  to: LocalDate,
  includeBills: boolean,
): DayPoint[] {
  if (to < from) return []
  const spent = new Map<LocalDate, Sen>()
  const income = new Map<LocalDate, Sen>()
  for (const t of transactions) {
    if (t.date < from || t.date > to) continue
    if (t.type === 'income') income.set(t.date, (income.get(t.date) ?? 0) + t.amount)
    else if (countsAsSpending(t, includeBills)) spent.set(t.date, (spent.get(t.date) ?? 0) + spendEffect(t))
  }
  const days = daysBetween(from, to) + 1
  return Array.from({ length: days }, (_, i) => {
    const date = addDays(from, i)
    return { date, spent: spent.get(date) ?? 0, income: income.get(date) ?? 0 }
  })
}

export interface RangeSummary {
  totalSpent: Sen
  totalIncome: Sen
  days: number
  averagePerDay: Sen
  biggestDay: { date: LocalDate; amount: Sen } | null
}

export function summariseRange(points: DayPoint[]): RangeSummary {
  const totalSpent = points.reduce((n, p) => n + p.spent, 0)
  const totalIncome = points.reduce((n, p) => n + p.income, 0)
  let biggest: DayPoint | null = null
  for (const p of points) if (p.spent > 0 && (biggest === null || p.spent > biggest.spent)) biggest = p
  return {
    totalSpent,
    totalIncome,
    days: points.length,
    averagePerDay: points.length === 0 ? 0 : Math.floor(totalSpent / points.length),
    biggestDay: biggest ? { date: biggest.date, amount: biggest.spent } : null,
  }
}

export interface Bucket {
  start: LocalDate
  end: LocalDate
  spent: Sen
  income: Sen
  /** The bucket runs past today, so its total is still growing. */
  partial: boolean
}

function bucketFor(
  transactions: Transaction[],
  start: LocalDate,
  end: LocalDate,
  todayLocal: LocalDate,
  includeBills: boolean,
): Bucket {
  const points = dailyPoints(transactions, start, end < todayLocal ? end : todayLocal, includeBills)
  const s = summariseRange(points)
  return { start, end, spent: s.totalSpent, income: s.totalIncome, partial: end > todayLocal }
}

/** The last `weeks` Monday-to-Sunday weeks, oldest first. The last one is this week so far. */
export function weeklyBuckets(
  transactions: Transaction[],
  todayLocal: LocalDate,
  weeks: number,
  includeBills: boolean,
): Bucket[] {
  const thisMonday = startOfWeek(todayLocal)
  return Array.from({ length: weeks }, (_, i) => {
    const start = addDays(thisMonday, -7 * (weeks - 1 - i))
    return bucketFor(transactions, start, addDays(start, 6), todayLocal, includeBills)
  })
}

/** The last `months` calendar months, oldest first. The last one is this month so far. */
export function monthlyBuckets(
  transactions: Transaction[],
  todayLocal: LocalDate,
  months: number,
  includeBills: boolean,
): Bucket[] {
  const thisMonth = startOfMonth(todayLocal)
  return Array.from({ length: months }, (_, i) => {
    const start = addMonths(thisMonth, -(months - 1 - i))
    return bucketFor(transactions, start, addDays(addMonths(start, 1), -1), todayLocal, includeBills)
  })
}

/** Spending per category between two dates inclusive, biggest first (ties A to Z). */
export function categoryTotals(
  transactions: Transaction[],
  from: LocalDate,
  to: LocalDate,
  includeBills: boolean,
): CategorySpend[] {
  const totals = new Map<string, Sen>()
  for (const t of transactions) {
    if (t.date < from || t.date > to || t.type === 'income' || !countsAsSpending(t, includeBills)) continue
    totals.set(t.category, (totals.get(t.category) ?? 0) + spendEffect(t))
  }
  return [...totals]
    .map(([category, total]) => ({ category, total }))
    .filter((c) => c.total > 0)
    .sort((a, b) => b.total - a.total || a.category.localeCompare(b.category))
}

/** The most recent cycle that ended before the current one began. */
export function previousCycle(cycles: PayCycle[], current: PayCycle): PayCycle | null {
  const earlier = cycles.filter((c) => c.endDate < current.startDate)
  if (earlier.length === 0) return null
  return earlier.reduce((best, c) => (c.endDate > best.endDate ? c : best))
}

function cumulative(points: DayPoint[]): Sen[] {
  let running = 0
  return points.map((p) => (running += p.spent))
}

export interface CycleDayRow {
  day: number // 1 is the first day of the cycle
  current: Sen | null // null after today
  previous: Sen | null // null after the earlier cycle ended
}

export interface CycleComparison {
  rows: CycleDayRow[]
  dayOfCycle: number
  currentToDate: Sen
  previousToDate: Sen
  previousTotal: Sen
}

/** Running total of spending by day of cycle, this cycle against an earlier one. */
export function compareCycles(
  transactions: Transaction[],
  current: PayCycle,
  previous: PayCycle,
  todayLocal: LocalDate,
  includeBills: boolean,
): CycleComparison {
  const currentLength = daysBetween(current.startDate, current.endDate) + 1
  const previousLength = daysBetween(previous.startDate, previous.endDate) + 1
  const dayOfCycle = Math.min(currentLength, Math.max(0, daysBetween(current.startDate, todayLocal) + 1))

  const cur = cumulative(
    dailyPoints(transactions, current.startDate, addDays(current.startDate, Math.max(0, dayOfCycle - 1)), includeBills),
  ).slice(0, dayOfCycle)
  const prev = cumulative(dailyPoints(transactions, previous.startDate, previous.endDate, includeBills))

  const rows: CycleDayRow[] = Array.from({ length: Math.max(currentLength, previousLength) }, (_, i) => ({
    day: i + 1,
    current: i < cur.length ? cur[i] : null,
    previous: i < prev.length ? prev[i] : null,
  }))
  const previousTotal = prev[prev.length - 1] ?? 0
  return {
    rows,
    dayOfCycle,
    currentToDate: cur[cur.length - 1] ?? 0,
    previousToDate: dayOfCycle === 0 ? 0 : (prev[Math.min(dayOfCycle, prev.length) - 1] ?? 0),
    previousTotal,
  }
}
