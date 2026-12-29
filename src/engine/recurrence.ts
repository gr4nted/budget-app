import type { Commitment, Frequency, LocalDate, PayCycle, RecurringCommitment } from '../types'
import { addDays, addMonths } from '../utils/dates'

const MAX_STEPS = 5000 // far more than any real bill; stops a bad date from looping forever

/** The nth due date (0 is the start date). */
export function occurrenceDate(start: LocalDate, frequency: Frequency, n: number): LocalDate {
  switch (frequency) {
    case 'weekly':
      return addDays(start, 7 * n)
    case 'fortnightly':
      return addDays(start, 14 * n)
    case 'monthly':
      return addMonths(start, n)
    case 'yearly':
      return addMonths(start, 12 * n)
  }
}

/** Every due date from `from` to `to`, both inclusive. */
export function occurrencesBetween(
  start: LocalDate,
  frequency: Frequency,
  from: LocalDate,
  to: LocalDate,
): LocalDate[] {
  const dates: LocalDate[] = []
  for (let n = 0; n < MAX_STEPS; n++) {
    const date = occurrenceDate(start, frequency, n)
    if (date > to) break
    if (date >= from) dates.push(date)
  }
  return dates
}

/** The first due date on or after `todayLocal`. */
export function nextDueDate(template: RecurringCommitment, todayLocal: LocalDate): LocalDate {
  for (let n = 0; n < MAX_STEPS; n++) {
    const date = occurrenceDate(template.startDate, template.frequency, n)
    if (date >= todayLocal) return date
  }
  return template.startDate
}

/** Predictable, so generating the same bill twice just finds it already there. */
export function commitmentIdFor(recurringId: string, dueDate: LocalDate): string {
  return `${recurringId}-${dueDate}`
}

export interface CommitmentChanges {
  upsert: Commitment[]
  remove: string[]
}

/**
 * Works out what must change so the stored bills match the templates:
 * - every active template gets a bill for each due date inside the cycle;
 * - unpaid bills follow their template when its name, amount or category changes;
 * - unpaid bills that no longer belong (paused or deleted template, moved start date) go.
 * Paid and skipped bills are history and are never touched.
 */
export function planRecurringSync(
  templates: RecurringCommitment[],
  existing: Commitment[],
  cycle: PayCycle,
): CommitmentChanges {
  const byId = new Map(templates.map((t) => [t.id, t]))
  const existingIds = new Set(existing.map((c) => c.id))
  const upsert: Commitment[] = []
  const remove: string[] = []

  for (const bill of existing) {
    if (bill.recurringId === undefined || bill.status !== 'upcoming') continue
    const template = byId.get(bill.recurringId)
    const stillDue =
      template !== undefined &&
      template.active &&
      occurrencesBetween(template.startDate, template.frequency, bill.dueDate, bill.dueDate).length === 1
    if (!stillDue) {
      remove.push(bill.id)
    } else if (
      bill.name !== template.name ||
      bill.amount !== template.amount ||
      bill.category !== template.category
    ) {
      upsert.push({ ...bill, name: template.name, amount: template.amount, category: template.category })
    }
  }

  for (const template of templates) {
    if (!template.active) continue
    const dates = occurrencesBetween(template.startDate, template.frequency, cycle.startDate, cycle.endDate)
    for (const dueDate of dates) {
      const id = commitmentIdFor(template.id, dueDate)
      if (existingIds.has(id)) continue
      upsert.push({
        id,
        name: template.name,
        amount: template.amount,
        dueDate,
        category: template.category,
        status: 'upcoming',
        recurringId: template.id,
      })
    }
  }

  return { upsert, remove }
}
