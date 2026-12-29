import type { Budget, LocalDate, PayCycle, Sen } from '../types'
import { addDays, addMonths, daysBetween } from '../utils/dates'
import { makeBudgetId } from './budgets'

export type CyclePreset = 'weekly' | 'fortnightly' | 'monthly' | 'custom'

/** The last day of a cycle that starts on `start`. Custom has no rule, so it returns null. */
export function presetEndDate(start: LocalDate, preset: CyclePreset): LocalDate | null {
  switch (preset) {
    case 'weekly':
      return addDays(start, 6)
    case 'fortnightly':
      return addDays(start, 13)
    case 'monthly':
      return addDays(addMonths(start, 1), -1)
    case 'custom':
      return null
  }
}

/** The day after the previous cycle ends, with the same shape (weekly, monthly or same length). */
export function suggestNextCycle(previous: PayCycle): { startDate: LocalDate; endDate: LocalDate } {
  const startDate = addDays(previous.endDate, 1)
  const isMonthly = previous.endDate === presetEndDate(previous.startDate, 'monthly')
  const endDate = isMonthly
    ? (presetEndDate(startDate, 'monthly') as LocalDate)
    : addDays(startDate, daysBetween(previous.startDate, previous.endDate))
  return { startDate, endDate }
}

export type CyclePlan =
  | { ok: true; cycle: PayCycle; previous?: PayCycle }
  | { ok: false; error: string }

/**
 * Starting a cycle. If the latest cycle is still running on the new start date it is shortened
 * to end the day before, so cycles never overlap and past spending stays with the right cycle.
 */
export function planNewCycle(
  existing: PayCycle[],
  input: { startDate: LocalDate; endDate: LocalDate; income: Sen },
): CyclePlan {
  if (input.endDate < input.startDate) return { ok: false, error: 'The end date must be on or after the start date.' }
  const latest = [...existing].sort((a, b) => a.startDate.localeCompare(b.startDate)).at(-1)
  if (latest !== undefined && input.startDate <= latest.startDate) {
    return { ok: false, error: 'The new cycle must start after your current one starts.' }
  }
  const cycle: PayCycle = {
    id: `cycle-${input.startDate}`,
    startDate: input.startDate,
    endDate: input.endDate,
    income: input.income,
  }
  if (latest !== undefined && latest.endDate >= input.startDate) {
    return { ok: true, cycle, previous: { ...latest, endDate: addDays(input.startDate, -1) } }
  }
  return { ok: true, cycle }
}

export type CycleEditPlan = { ok: true; cycle: PayCycle } | { ok: false; error: string }

/** Changing the end date or expected income of a cycle that already exists. */
export function planCycleEdit(
  existing: PayCycle[],
  cycle: PayCycle,
  changes: { endDate: LocalDate; income: Sen },
): CycleEditPlan {
  if (changes.endDate < cycle.startDate) return { ok: false, error: 'The end date must be on or after the start date.' }
  const next = existing
    .filter((c) => c.startDate > cycle.startDate)
    .sort((a, b) => a.startDate.localeCompare(b.startDate))[0]
  if (next !== undefined && changes.endDate >= next.startDate) {
    return { ok: false, error: 'This would overlap the next cycle, which starts on that date or earlier.' }
  }
  return { ok: true, cycle: { ...cycle, endDate: changes.endDate, income: changes.income } }
}

/** The previous cycle's budgets, re-created for the new cycle. */
export function copyBudgets(budgets: Budget[], fromCycleId: string, toCycleId: string): Budget[] {
  return budgets
    .filter((b) => b.payCycleId === fromCycleId)
    .map((b) => ({ ...b, id: makeBudgetId(toCycleId, b.category), payCycleId: toCycleId }))
}
