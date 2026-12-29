import type { Budget, BudgetSnapshot, BudgetState, LocalDate, SavingsGoal, Sen, Transaction } from '../types'
import { addDays, daysBetween, formatLongDate, formatShortDate } from '../utils/dates'
import { formatMYR } from '../utils/money'
import { calculateBudgetProgress } from './budgets'
import type { Forecast } from './forecasting'
import { calculateGoalProgress } from './savings'
import { isDiscretionary, spendEffect } from './transactionMath'

export type InsightSeverity = 'alert' | 'warning' | 'info' | 'good'

export interface Insight {
  /** Stable, so the screen can use it as a key and tests can find it. */
  id: string
  severity: InsightSeverity
  title: string
  detail: string
  /** Where tapping it should go. */
  to?: string
}

export interface InsightInput {
  state: BudgetState
  snapshot: BudgetSnapshot
  forecast: Forecast
  budgets: Budget[]
  goals: SavingsGoal[]
  todayLocal: LocalDate
}

/** A change smaller than this, in sen or percent, is noise rather than a pattern. */
export const MIN_CHANGE_SEN = 2_000 // RM20
export const MIN_CHANGE_PERCENT = 25
/** A bill due within this many days is worth mentioning. */
export const BILL_WARNING_DAYS = 3

const RANK: Record<InsightSeverity, number> = { alert: 0, warning: 1, info: 2, good: 3 }

export interface WeeklyComparison {
  /** Both weeks are covered by history. Without it a comparison would mislead. */
  hasTwoWeeks: boolean
  thisWeek: Sen
  lastWeek: Sen
  categories: { category: string; thisWeek: Sen; lastWeek: Sen }[]
}

/**
 * Discretionary spending over the 7 full days before today, against the 7 days before that.
 * Today is left out, like the forecast does, so a half-finished day does not skew the result.
 */
export function weeklyComparison(transactions: Transaction[], todayLocal: LocalDate): WeeklyComparison {
  const thisStart = addDays(todayLocal, -7)
  const thisEnd = addDays(todayLocal, -1)
  const lastStart = addDays(todayLocal, -14)
  const lastEnd = addDays(todayLocal, -8)

  let earliest: LocalDate | null = null
  const byCategory = new Map<string, { thisWeek: Sen; lastWeek: Sen }>()
  let thisWeek = 0
  let lastWeek = 0

  for (const t of transactions) {
    if (earliest === null || t.date < earliest) earliest = t.date
    if (!isDiscretionary(t)) continue
    const effect = spendEffect(t)
    if (effect === 0) continue
    const inThis = t.date >= thisStart && t.date <= thisEnd
    const inLast = t.date >= lastStart && t.date <= lastEnd
    if (!inThis && !inLast) continue
    const row = byCategory.get(t.category) ?? { thisWeek: 0, lastWeek: 0 }
    if (inThis) {
      row.thisWeek += effect
      thisWeek += effect
    } else {
      row.lastWeek += effect
      lastWeek += effect
    }
    byCategory.set(t.category, row)
  }

  return {
    hasTwoWeeks: earliest !== null && daysBetween(earliest, todayLocal) >= 14,
    thisWeek,
    lastWeek,
    categories: [...byCategory]
      .map(([category, v]) => ({ category, ...v }))
      .filter((c) => c.thisWeek > 0 || c.lastWeek > 0)
      .sort((a, b) => b.thisWeek - a.thisWeek || a.category.localeCompare(b.category)),
  }
}

/** Whole percent change from `from` to `to`. Only call with from > 0. */
function percentChange(from: Sen, to: Sen): number {
  return Math.round(((to - from) * 100) / from)
}

function plural(n: number, word: string): string {
  return `${n} ${word}${n === 1 ? '' : 's'}`
}

/**
 * Plain observations from real data, most urgent first. Pure: it reads nothing and saves nothing.
 * Each rule is deliberately quiet, so what does appear is worth reading.
 */
export function generateInsights(input: InsightInput): Insight[] {
  const { state, snapshot, forecast, budgets, goals, todayLocal } = input
  const insights: Insight[] = []

  // Bills that are late or about to be.
  const bills = state.commitments
    .filter((c) => c.status === 'upcoming' && daysBetween(todayLocal, c.dueDate) <= BILL_WARNING_DAYS)
    .sort((a, b) => a.dueDate.localeCompare(b.dueDate))
  for (const bill of bills) {
    const days = daysBetween(todayLocal, bill.dueDate)
    if (days < 0) {
      insights.push({
        id: `bill-overdue-${bill.id}`,
        severity: 'alert',
        title: `${bill.name} is overdue`,
        detail: `${formatMYR(bill.amount)} was due on ${formatShortDate(bill.dueDate)}.`,
        to: '/bills',
      })
    } else {
      insights.push({
        id: `bill-soon-${bill.id}`,
        severity: 'warning',
        title: days === 0 ? `${bill.name} is due today` : `${bill.name} is due in ${plural(days, 'day')}`,
        detail: `${formatMYR(bill.amount)} is already set aside for it.`,
        to: '/bills',
      })
    }
  }

  // Budgets: over the limit, or close to it.
  for (const p of calculateBudgetProgress(budgets, state.transactions, state.payCycle, todayLocal)) {
    if (p.status === 'over') {
      insights.push({
        id: `budget-over-${p.budget.category}`,
        severity: 'alert',
        title: `${p.budget.category} is over budget`,
        detail: `${formatMYR(p.spent)} spent of ${formatMYR(p.budget.limit)}, over by ${formatMYR(-p.remaining)}.`,
        to: '/budgets',
      })
    } else if (p.status === 'warning') {
      insights.push({
        id: `budget-near-${p.budget.category}`,
        severity: 'warning',
        title: `${p.budget.category} is at ${p.percentUsed}% of its budget`,
        detail: `${formatMYR(p.remaining)} left for the next ${plural(snapshot.remainingDays, 'day')}.`,
        to: '/budgets',
      })
    }
  }

  // Where the cycle is heading at the recent pace.
  if (forecast.avgDaily7 > 0) {
    if (!forecast.onTrack) {
      const shortfall = -forecast.projectedEndAvailable
      const daysLeft = Math.floor(Math.max(0, snapshot.availableBalance) / forecast.avgDaily7)
      const when =
        snapshot.availableBalance <= 0
          ? 'You have already used all your available money.'
          : `Your money runs out around ${formatLongDate(addDays(todayLocal, daysLeft))}.`
      insights.push({
        id: 'forecast-short',
        severity: 'alert',
        title: 'At this pace you will run short',
        detail: `${when} Keeping to about ${formatMYR(snapshot.dailyAllowance)} a day avoids a ${formatMYR(shortfall)} shortfall.`,
        to: '/',
      })
    } else if (snapshot.dailyAllowance > 0 && forecast.avgDaily7 * 100 <= snapshot.dailyAllowance * 80) {
      insights.push({
        id: 'forecast-under',
        severity: 'good',
        title: 'You are spending less than your allowance',
        detail: `About ${formatMYR(forecast.avgDaily7)} a day against an allowance of ${formatMYR(snapshot.dailyAllowance)}.`,
      })
    }
  }

  // Savings goals that need a faster pace to meet their date.
  for (const goal of goals) {
    const progress = calculateGoalProgress(goal, state.contributions, todayLocal)
    if (progress.onTrack === false && progress.requiredPerDay !== null && goal.targetDate !== undefined) {
      insights.push({
        id: `goal-behind-${goal.id}`,
        severity: 'warning',
        title: `${goal.name} is behind pace`,
        detail: `Saving ${formatMYR(progress.requiredPerDay)} a day would reach it by ${formatLongDate(goal.targetDate)}.`,
        to: '/goals',
      })
    }
  }

  // Week on week, once there are two full weeks to compare.
  const week = weeklyComparison(state.transactions, todayLocal)
  if (week.hasTwoWeeks && week.lastWeek > 0) {
    const diff = week.thisWeek - week.lastWeek
    const pct = percentChange(week.lastWeek, week.thisWeek)
    if (diff >= MIN_CHANGE_SEN && pct >= MIN_CHANGE_PERCENT) {
      insights.push({
        id: 'week-up',
        severity: 'warning',
        title: `Your daily spending is up ${pct}% on last week`,
        detail: `About ${formatMYR(Math.floor(week.thisWeek / 7))} a day, against ${formatMYR(Math.floor(week.lastWeek / 7))}.`,
        to: '/insights',
      })
    } else if (-diff >= MIN_CHANGE_SEN && -pct >= MIN_CHANGE_PERCENT) {
      insights.push({
        id: 'week-down',
        severity: 'good',
        title: `Your daily spending is down ${-pct}% on last week`,
        detail: `About ${formatMYR(Math.floor(week.thisWeek / 7))} a day, against ${formatMYR(Math.floor(week.lastWeek / 7))}.`,
        to: '/insights',
      })
    }
  }
  if (week.hasTwoWeeks) {
    const changes = week.categories
      .filter((c) => c.lastWeek > 0)
      .map((c) => ({ ...c, diff: c.thisWeek - c.lastWeek, pct: percentChange(c.lastWeek, c.thisWeek) }))
    const up = changes
      .filter((c) => c.diff >= MIN_CHANGE_SEN && c.pct >= MIN_CHANGE_PERCENT)
      .sort((a, b) => b.diff - a.diff || a.category.localeCompare(b.category))
      .slice(0, 2)
    for (const c of up) {
      insights.push({
        id: `category-up-${c.category}`,
        severity: 'info',
        title: `${c.category} is up ${c.pct}% on last week`,
        detail: `${formatMYR(c.thisWeek)} over the last 7 days, against ${formatMYR(c.lastWeek)} the week before.`,
        to: '/insights',
      })
    }
    const down = changes
      .filter((c) => -c.diff >= MIN_CHANGE_SEN && -c.pct >= MIN_CHANGE_PERCENT)
      .sort((a, b) => a.diff - b.diff || a.category.localeCompare(b.category))[0]
    if (down) {
      insights.push({
        id: `category-down-${down.category}`,
        severity: 'good',
        title: `${down.category} is down ${-down.pct}% on last week`,
        detail: `${formatMYR(down.thisWeek)} over the last 7 days, against ${formatMYR(down.lastWeek)} the week before.`,
        to: '/insights',
      })
    }
  }

  // Most urgent first. The sort is stable, so equal severities keep the order they were found in.
  return insights.sort((a, b) => RANK[a.severity] - RANK[b.severity])
}
