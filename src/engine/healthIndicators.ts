import type { Budget, BudgetSnapshot, BudgetState, LocalDate, SavingsGoal, Sen } from '../types'
import { daysBetween, formatShortDate } from '../utils/dates'
import { formatMYR } from '../utils/money'
import { calculateBudgetProgress, WARNING_PERCENT } from './budgets'
import { dailySpendingSeries, projectForecasts } from './forecastMethods'
import { calculateGoalProgress } from './savings'

/**
 * Five separate measures of how things are going. There is deliberately no combined score:
 * one number would hide which part needs attention, and the weights would be a guess.
 * Each indicator stands alone with a status, a plain headline and one line of detail.
 */

/** 'unknown' means there is not enough data to judge, which is different from fine. */
export type HealthStatus = 'good' | 'watch' | 'concern' | 'unknown'

export type HealthId = 'consistency' | 'budgets' | 'savings' | 'coverage' | 'projection'

export interface HealthIndicator {
  id: HealthId
  title: string
  status: HealthStatus
  headline: string
  detail: string
  /** The screen with more on this measure. */
  link: { to: string; label: string }
}

export interface HealthInput {
  state: BudgetState
  snapshot: BudgetSnapshot
  budgets: Budget[]
  goals: SavingsGoal[]
  todayLocal: LocalDate
}

/** Need a week of spending to say whether it is steady. */
export const MIN_CONSISTENCY_DAYS = 7
export const CONSISTENCY_WINDOW = 14
/** Spread (standard deviation) up to this share of the average day counts as steady. */
export const CONSISTENCY_LIMIT = 1

function listNames(names: string[]): string {
  if (names.length <= 1) return names.join('')
  return `${names.slice(0, -1).join(', ')} and ${names[names.length - 1]}`
}

function plural(n: number, one: string, many: string): string {
  return n === 1 ? one : many
}

/** How steady daily spending has been, from whole days before today. Never worse than 'watch'. */
export function spendingConsistency({ state, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'consistency', title: 'Spending consistency', link: { to: '/analytics', label: 'Analytics' } } as const
  const earliest = state.transactions.reduce<LocalDate | null>(
    (min, t) => (t.date <= todayLocal && (min === null || t.date < min) ? t.date : min),
    null,
  )
  const historyDays = earliest === null ? 0 : daysBetween(earliest, todayLocal)
  if (historyDays < MIN_CONSISTENCY_DAYS) {
    return {
      ...base,
      status: 'unknown',
      headline: 'Not enough history yet',
      detail: `It needs at least ${MIN_CONSISTENCY_DAYS} days of spending to say how steady it is.`,
    }
  }

  const days = Math.min(CONSISTENCY_WINDOW, historyDays)
  const series = dailySpendingSeries(state.transactions, todayLocal, days)
  const total = series.reduce((n, v) => n + v, 0)
  if (total <= 0) {
    return { ...base, status: 'unknown', headline: 'No spending to measure', detail: `You have not spent anything in the last ${days} days.` }
  }

  const mean = total / days
  const spread = Math.sqrt(series.reduce((n, v) => n + (v - mean) ** 2, 0) / days)
  if (spread <= mean * CONSISTENCY_LIMIT) {
    return {
      ...base,
      status: 'good',
      headline: 'Steady',
      detail: `Your daily spending stays fairly close to its ${formatMYR(Math.round(mean))} average over the last ${days} days.`,
    }
  }
  const biggest = Math.max(...series)
  return {
    ...base,
    status: 'watch',
    headline: 'Uneven',
    detail: `Your biggest day was ${formatMYR(biggest)}, ${Math.round((biggest * 100) / total)}% of the last ${days} days of spending. Spreading purchases out makes planning easier.`,
  }
}

/** How this cycle's budgets are holding up. */
export function budgetAdherence({ state, budgets, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'budgets', title: 'Budget adherence', link: { to: '/budgets', label: 'Budgets' } } as const
  const progress = calculateBudgetProgress(budgets, state.transactions, state.payCycle, todayLocal)
  if (progress.length === 0) {
    return { ...base, status: 'unknown', headline: 'No budgets set', detail: 'Set a budget for this cycle to see how closely you stick to it.' }
  }

  const n = progress.length
  const over = progress.filter((p) => p.status === 'over')
  const warning = progress.filter((p) => p.status === 'warning')
  if (over.length > 0) {
    const names = listNames(over.map((p) => p.budget.category))
    return {
      ...base,
      status: over.length * 2 >= n ? 'concern' : 'watch',
      headline: `${over.length} of ${n} over budget`,
      detail: `${names} ${plural(over.length, 'is', 'are')} over ${plural(over.length, 'its', 'their')} limit.`,
    }
  }
  if (warning.length > 0) {
    const names = listNames(warning.map((p) => p.budget.category))
    return {
      ...base,
      status: 'watch',
      headline: `${warning.length} close to the limit`,
      detail: `${names} ${plural(warning.length, 'is', 'are')} at ${WARNING_PERCENT}% or more of ${plural(warning.length, 'its', 'their')} limit.`,
    }
  }
  return {
    ...base,
    status: 'good',
    headline: n === 1 ? 'Within budget' : `All ${n} budgets on track`,
    detail: `None has reached ${WARNING_PERCENT}% of its limit.`,
  }
}

/** Overall progress toward goals, and whether any are behind pace for their target date. */
export function savingsProgress({ state, goals, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'savings', title: 'Savings progress', link: { to: '/goals', label: 'Goals' } } as const
  if (goals.length === 0) {
    return { ...base, status: 'unknown', headline: 'No savings goals', detail: 'Create a goal to track your progress.' }
  }

  let saved = 0
  let target = 0
  let judged = 0
  const behind: string[] = []
  for (const goal of goals) {
    const p = calculateGoalProgress(goal, state.contributions, todayLocal)
    saved += Math.min(p.saved, goal.targetAmount) // extra beyond a target should not hide a shortfall elsewhere
    target += goal.targetAmount
    if (p.completed || p.onTrack === true) judged++
    else if (p.onTrack === false) {
      judged++
      behind.push(goal.name)
    }
  }
  const headline = `${Math.floor((saved * 100) / target)}% saved so far`

  if (behind.length > 0) {
    return {
      ...base,
      status: behind.length === judged ? 'concern' : 'watch',
      headline,
      detail: `${listNames(behind)} ${plural(behind.length, 'is', 'are')} behind pace for ${plural(behind.length, 'its', 'their')} target date.`,
    }
  }
  if (judged === 0) {
    return {
      ...base,
      status: 'unknown',
      headline,
      detail: 'Whether you are on pace shows after a week of saving toward a goal that has a target date.',
    }
  }
  return { ...base, status: 'good', headline, detail: 'Every goal that can be judged is complete or on pace.' }
}

/** Can the money you have cover the bills still due this cycle? */
export function commitmentCoverage({ state, snapshot, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'coverage', title: 'Bill coverage', link: { to: '/bills', label: 'Bills' } } as const
  const reserved = snapshot.reservedAmount
  const overdue = state.commitments.filter((c) => c.status === 'upcoming' && c.dueDate < todayLocal).length
  const overdueNote = overdue > 0 ? ` ${overdue} ${plural(overdue, 'bill is', 'bills are')} overdue.` : ''

  if (reserved === 0) {
    return { ...base, status: 'good', headline: 'No bills due this cycle', detail: 'Nothing is set aside for bills right now.' }
  }

  // What you could put toward bills: the balance, less what is held or saved for goals.
  const funds: Sen = snapshot.currentBalance - snapshot.heldAmount - snapshot.savedAmount
  const due = formatShortDate(state.payCycle.endDate)
  const facts = `You have ${formatMYR(funds)} for ${formatMYR(reserved)} of bills due by ${due}.${overdueNote}`

  if (funds < reserved) {
    return {
      ...base,
      status: 'concern',
      headline: `Short by ${formatMYR(reserved - funds)}`,
      detail: `Bills due by ${due} come to ${formatMYR(reserved)}, and you have ${formatMYR(Math.max(0, funds))} available for them after goals and holds.${overdueNote}`,
    }
  }
  if (funds * 2 < reserved * 3) {
    return { ...base, status: 'watch', headline: 'Covered, with little to spare', detail: facts }
  }
  if (overdue > 0) {
    return { ...base, status: 'watch', headline: 'Covered, but a bill is overdue', detail: facts }
  }
  return { ...base, status: 'good', headline: 'Bills covered', detail: facts }
}

function money(sen: Sen): string {
  return formatMYR(Math.abs(sen))
}

/** Where the forecasts say you finish the cycle. */
export function projectedCashPosition({ state, snapshot, todayLocal }: HealthInput): HealthIndicator {
  const base = { id: 'projection', title: 'Projected cash position', link: { to: '/forecast', label: 'Forecast' } } as const
  const { methods } = projectForecasts(state.transactions, snapshot, todayLocal)
  if (methods.length === 0) {
    return { ...base, status: 'unknown', headline: 'No forecast yet', detail: 'It needs spending from at least one earlier day.' }
  }

  const ends = methods.map((m) => m.projectedEndAvailable)
  const low = Math.min(...ends)
  const high = Math.max(...ends)
  const onTrack = methods.filter((m) => m.onTrack).length
  const earliestRunOut = methods
    .map((m) => m.runsOutOn)
    .filter((d): d is LocalDate => d !== null)
    .sort()[0]

  let headline: string
  if (low >= 0) headline = low === high ? `About ${money(low)} left` : `About ${money(low)} to ${money(high)} left`
  else if (high < 0) headline = low === high ? `About ${money(low)} short` : `About ${money(high)} to ${money(low)} short`
  else headline = `Between ${money(low)} short and ${money(high)} left`

  if (onTrack === methods.length) {
    return { ...base, status: 'good', headline, detail: 'Every estimate ends the cycle with money to spare.' }
  }
  const when = earliestRunOut ? ` Money runs out around ${formatShortDate(earliestRunOut)} at the earliest.` : ''
  if (onTrack === 0) {
    return { ...base, status: 'concern', headline, detail: `Every estimate runs out of money before the cycle ends.${when}` }
  }
  return { ...base, status: 'watch', headline, detail: `Some estimates run out of money before the cycle ends.${when}` }
}

/** The five indicators in a fixed order. */
export function healthIndicators(input: HealthInput): HealthIndicator[] {
  return [
    spendingConsistency(input),
    budgetAdherence(input),
    savingsProgress(input),
    commitmentCoverage(input),
    projectedCashPosition(input),
  ]
}

/** How many indicators are worth a look. 'unknown' is not counted: it means no data, not a problem. */
export function attentionCount(indicators: HealthIndicator[]): number {
  return indicators.filter((i) => i.status === 'watch' || i.status === 'concern').length
}
