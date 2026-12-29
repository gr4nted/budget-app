import type { LocalDate, SavingsContribution, SavingsGoal, Sen } from '../types'
import { addDays, daysBetween } from '../utils/dates'
import { sum } from './transactionMath'

export interface GoalProgress {
  saved: Sen
  remaining: Sen
  percent: number // whole number, 100 once complete
  completed: boolean
  /** When the goal is reached if you keep saving at your pace so far. Null if unknown. */
  estimatedCompletion: LocalDate | null
  /** Per day, to reach the target date. Null without a target date or once complete. */
  requiredPerDay: Sen | null
  daysLeftToTarget: number | null
  /** Does your pace reach the target date? Null when there is nothing to judge yet. */
  onTrack: boolean | null
}

const MAX_ESTIMATE_DAYS = 3650 // beyond ten years is not a useful estimate
/** A pace from one or two days of saving is noise, so wait a week before estimating. */
export const MIN_DAYS_FOR_PACE = 7

export function calculateGoalProgress(
  goal: SavingsGoal,
  contributions: SavingsContribution[],
  todayLocal: LocalDate,
): GoalProgress {
  const mine = contributions.filter((c) => c.goalId === goal.id)
  const saved = Math.max(0, sum(mine.map((c) => c.amount)))
  const remaining = Math.max(0, goal.targetAmount - saved)
  const completed = remaining === 0
  const percent = completed ? 100 : Math.floor((saved * 100) / goal.targetAmount)

  // Pace: net amount saved divided by the days since the first contribution, counting today.
  let estimatedCompletion: LocalDate | null = null
  let paceKnown = false
  if (!completed && saved > 0 && mine.length > 0) {
    const firstDate = mine.reduce((min, c) => (c.date < min ? c.date : min), mine[0].date)
    const daysElapsed = Math.max(1, daysBetween(firstDate, todayLocal) + 1)
    paceKnown = daysElapsed >= MIN_DAYS_FOR_PACE
    const daysToGo = Math.ceil((remaining * daysElapsed) / saved)
    if (paceKnown && daysToGo <= MAX_ESTIMATE_DAYS) estimatedCompletion = addDays(todayLocal, daysToGo)
  }

  let requiredPerDay: Sen | null = null
  let daysLeftToTarget: number | null = null
  let onTrack: boolean | null = null

  if (goal.targetDate !== undefined) {
    daysLeftToTarget = daysBetween(todayLocal, goal.targetDate)
    if (completed) {
      onTrack = true
    } else {
      requiredPerDay = Math.ceil(remaining / Math.max(1, daysLeftToTarget))
      if (paceKnown) {
        onTrack = estimatedCompletion !== null && estimatedCompletion <= goal.targetDate
      }
    }
  }

  return {
    saved,
    remaining,
    percent,
    completed,
    estimatedCompletion,
    requiredPerDay,
    daysLeftToTarget,
    onTrack,
  }
}

export interface GoalSavingImpact {
  before: GoalProgress
  after: GoalProgress
  /** How many days earlier the goal finishes at your pace. Null until there is a pace to compare. */
  daysSooner: number | null
}

/** What would happen to a goal if `amount` went into it today. Pure: nothing is saved. */
export function goalImpactOfSaving(
  goal: SavingsGoal,
  contributions: SavingsContribution[],
  amount: Sen,
  todayLocal: LocalDate,
): GoalSavingImpact {
  const before = calculateGoalProgress(goal, contributions, todayLocal)
  const pretend: SavingsContribution = {
    id: 'simulated',
    goalId: goal.id,
    amount,
    date: todayLocal,
    createdAt: `${todayLocal}T00:00:00.000Z`,
  }
  const after = calculateGoalProgress(goal, [...contributions, pretend], todayLocal)
  const daysSooner =
    before.estimatedCompletion !== null && after.estimatedCompletion !== null
      ? daysBetween(after.estimatedCompletion, before.estimatedCompletion)
      : null
  return { before, after, daysSooner }
}
