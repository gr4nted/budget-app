import type { BudgetSnapshot, LocalDate, Sen, Transaction } from '../types'
import { addDays, daysBetween } from '../utils/dates'
import { isDiscretionary, spendEffect, sum } from './transactionMath'

export type ForecastMethodId = 'rolling' | 'weighted' | 'trend'

export interface MethodForecast {
  id: ForecastMethodId
  label: string
  /** One line on how it works, for the screen. */
  description: string
  /** Expected discretionary spending for a typical day from here on. */
  dailyEstimate: Sen
  /** Expected spending from now until the end of the cycle. */
  projectedRemainingSpend: Sen
  /** Available money at the end of the cycle if spending follows this method. */
  projectedEndAvailable: Sen
  onTrack: boolean
  /** The first day the money runs out, or null if it lasts to the end of the cycle. */
  runsOutOn: LocalDate | null
}

export type SpendingTrend = 'rising' | 'falling' | 'steady'

export interface ForecastSet {
  /** Whole days between the first transaction and today. */
  historyDays: number
  /** Empty when there is no history to learn from. */
  methods: MethodForecast[]
  /** Needs at least MIN_TREND_DAYS of history, otherwise null. */
  trend: SpendingTrend | null
  /** How much the daily spending is changing each week, in sen (negative when falling). */
  trendPerWeek: Sen | null
}

export const ROLLING_WINDOW = 7
export const TREND_WINDOW = 14
export const MIN_TREND_DAYS = 7
/** A weekly change smaller than this share of the average day is called steady. */
const TREND_THRESHOLD = 0.25

/**
 * Discretionary spending on each of the `windowDays` full days before today, oldest first.
 * Days with no spending count as 0. Bill payments are left out and refunds are netted off.
 */
export function dailySpendingSeries(
  transactions: Transaction[],
  todayLocal: LocalDate,
  windowDays: number,
): Sen[] {
  const dates = Array.from({ length: windowDays }, (_, i) => addDays(todayLocal, -(windowDays - i)))
  const totals = new Map(dates.map((d) => [d, 0]))
  for (const t of transactions) {
    if (!isDiscretionary(t) || !totals.has(t.date)) continue
    totals.set(t.date, totals.get(t.date)! + spendEffect(t))
  }
  return dates.map((d) => totals.get(d)!)
}

/** The plain average, rounded down to a whole sen. */
export function rollingAverage(series: Sen[]): Sen {
  return series.length === 0 ? 0 : Math.floor(sum(series) / series.length)
}

/** Recent days count more: the newest day has weight n, the oldest has weight 1. */
export function weightedMovingAverage(series: Sen[]): Sen {
  if (series.length === 0) return 0
  const weighted = series.reduce((total, value, i) => total + value * (i + 1), 0)
  const weights = (series.length * (series.length + 1)) / 2
  return Math.floor(weighted / weights)
}

/** Least-squares line through the series, with x = 0 for the oldest day. Null below 2 points. */
export function linearTrend(series: Sen[]): { slope: number; intercept: number } | null {
  const n = series.length
  if (n < 2) return null
  const sumX = (n * (n - 1)) / 2
  const sumXX = ((n - 1) * n * (2 * n - 1)) / 6
  const sumY = sum(series)
  const sumXY = series.reduce((total, y, x) => total + x * y, 0)
  const slope = (n * sumXY - sumX * sumY) / (n * sumXX - sumX * sumX)
  return { slope, intercept: (sumY - slope * sumX) / n }
}

/** Turns a per-day expectation into the cycle-end picture. `expected(k)`: k = 0 is today. */
function project(
  snapshot: BudgetSnapshot,
  todayLocal: LocalDate,
  expected: (k: number) => number,
): Pick<MethodForecast, 'projectedRemainingSpend' | 'projectedEndAvailable' | 'onTrack' | 'runsOutOn'> {
  // Today is partly spent already, so only the unspent part of a typical day is still to come.
  const perDay: Sen[] = []
  for (let k = 0; k < snapshot.remainingDays; k++) {
    const expectedSpend = Math.max(0, Math.round(expected(k)))
    perDay.push(k === 0 ? Math.max(0, expectedSpend - snapshot.spentToday) : expectedSpend)
  }

  let cumulative = 0
  let runsOutOn: LocalDate | null = null
  for (let k = 0; k < perDay.length; k++) {
    cumulative += perDay[k]
    if (runsOutOn === null && cumulative > snapshot.availableBalance) runsOutOn = addDays(todayLocal, k)
  }
  const projectedEndAvailable = snapshot.availableBalance - cumulative
  return {
    projectedRemainingSpend: cumulative,
    projectedEndAvailable,
    onTrack: projectedEndAvailable >= 0,
    runsOutOn,
  }
}

/**
 * Three ways of guessing the rest of the cycle, so the answer is a range rather than one number.
 * Pure: the caller passes the snapshot and today's date.
 */
export function projectForecasts(
  transactions: Transaction[],
  snapshot: BudgetSnapshot,
  todayLocal: LocalDate,
): ForecastSet {
  const earliest = transactions.reduce<LocalDate | null>(
    (min, t) => (min === null || t.date < min ? t.date : min),
    null,
  )
  const historyDays = earliest === null ? 0 : Math.max(0, daysBetween(earliest, todayLocal))
  if (historyDays === 0) return { historyDays, methods: [], trend: null, trendPerWeek: null }

  const methods: MethodForecast[] = []

  // A new user with 3 days of history is averaged over 3 days, not padded with zeros.
  const recent = dailySpendingSeries(transactions, todayLocal, Math.min(ROLLING_WINDOW, historyDays))
  const rolling = rollingAverage(recent)
  methods.push({
    id: 'rolling',
    label: 'Rolling average',
    description: 'Your typical day over the last week.',
    dailyEstimate: rolling,
    ...project(snapshot, todayLocal, () => rolling),
  })

  const weighted = weightedMovingAverage(recent)
  methods.push({
    id: 'weighted',
    label: 'Weighted average',
    description: 'Like the average, but recent days count more.',
    dailyEstimate: weighted,
    ...project(snapshot, todayLocal, () => weighted),
  })

  let trend: SpendingTrend | null = null
  let trendPerWeek: Sen | null = null
  if (historyDays >= MIN_TREND_DAYS) {
    const window = dailySpendingSeries(transactions, todayLocal, Math.min(TREND_WINDOW, historyDays))
    const line = linearTrend(window)!
    const n = window.length
    const weekly = line.slope * 7
    const mean = sum(window) / n
    trendPerWeek = Math.round(weekly)
    trend = mean > 0 && Math.abs(weekly) >= mean * TREND_THRESHOLD ? (weekly > 0 ? 'rising' : 'falling') : 'steady'
    // Today sits at x = n, the day after the newest day in the window.
    const at = (k: number) => line.intercept + line.slope * (n + k)
    methods.push({
      id: 'trend',
      label: 'Linear trend',
      description: 'Follows whether your daily spending is rising or falling.',
      dailyEstimate: Math.max(0, Math.round(at(0))),
      ...project(snapshot, todayLocal, at),
    })
  }

  return { historyDays, methods, trend, trendPerWeek }
}
