import type { LocalDate, PayCycle, Transaction } from '../types'
import { addDays, daysBetween, formatShortDate } from '../utils/dates'
import { formatMYR } from '../utils/money'

/**
 * Gentle checks before saving a transaction. They never block: real life has two identical coffees
 * and receipts entered late. They only ask the person to look once more.
 */

export type CheckKind = 'duplicate' | 'far-future' | 'long-ago' | 'before-cycle'

export interface TransactionCheck {
  kind: CheckKind
  message: string
}

/** A date more than this far from today is probably a typo in the year. */
export const FAR_DAYS = 366

export type Candidate = Pick<Transaction, 'id' | 'type' | 'amount' | 'category' | 'date' | 'description'>

const sameText = (a: string, b: string) => a.trim().toLowerCase() === b.trim().toLowerCase()

/** An existing record with the same type, amount, category, day and description. Edits ignore themselves. */
export function findDuplicate(existing: Transaction[], candidate: Candidate): Transaction | null {
  return (
    existing.find(
      (t) =>
        t.id !== candidate.id &&
        t.commitmentId === undefined && // a bill payment is made from the Bills screen, not typed in
        t.type === candidate.type &&
        t.amount === candidate.amount &&
        t.category === candidate.category &&
        t.date === candidate.date &&
        sameText(t.description, candidate.description),
    ) ?? null
  )
}

/**
 * What is worth a second look. Date checks only apply to a new record or when the date was changed
 * (`previousDate`), so editing the amount of an old record does not nag about its age.
 */
export function checkTransaction(
  existing: Transaction[],
  candidate: Candidate,
  todayLocal: LocalDate,
  cycle: PayCycle,
  previousDate?: LocalDate,
): TransactionCheck[] {
  const checks: TransactionCheck[] = []

  if (findDuplicate(existing, candidate)) {
    checks.push({
      kind: 'duplicate',
      message: `You already have the same ${candidate.type} of ${formatMYR(candidate.amount)} in ${candidate.category} on ${formatShortDate(candidate.date)}. Is this a duplicate?`,
    })
  }

  if (previousDate !== candidate.date) {
    if (candidate.date > addDays(todayLocal, FAR_DAYS)) {
      checks.push({ kind: 'far-future', message: 'That date is more than a year away. Check that the year is right.' })
    } else if (daysBetween(candidate.date, todayLocal) > FAR_DAYS) {
      checks.push({ kind: 'long-ago', message: 'That date is more than a year ago. Check that the year is right.' })
    } else if (candidate.date < cycle.startDate) {
      checks.push({
        kind: 'before-cycle',
        message: `This is dated before your current pay cycle began on ${formatShortDate(cycle.startDate)}. It still changes your balance, but it will not count toward this cycle's budgets or spending.`,
      })
    }
  }
  return checks
}
