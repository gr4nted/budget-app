import type {
  BudgetSnapshot,
  BudgetState,
  IsoTimestamp,
  LocalDate,
} from '../types'
import { daysBetween } from '../utils/dates'
import {
  balanceEffect,
  isDiscretionary,
  spendEffect,
  sum,
} from './transactionMath'

/**
 * Pure and deterministic: the same inputs always give the same output.
 * `todayLocal` says which day it is; `nowIso` is only used to decide whether a hold has expired.
 */
export function calculateSnapshot(
  state: BudgetState,
  todayLocal: LocalDate,
  nowIso: IsoTimestamp,
): BudgetSnapshot {
  const { payCycle } = state

  // Transactions dated after today have not happened yet.
  const counted = state.transactions.filter((t) => t.date <= todayLocal)

  const openingTotal = sum(state.accounts.map((a) => a.openingBalance))
  const currentBalance = openingTotal + sum(counted.map(balanceEffect))

  const reservedAmount = sum(
    state.commitments
      .filter((c) => c.status === 'upcoming' && c.dueDate <= payCycle.endDate)
      .map((c) => c.amount),
  )

  const nowMs = Date.parse(nowIso)
  const heldAmount = sum(
    state.wishlistHolds
      .filter((h) => h.status === 'holding' && Date.parse(h.expiresAt) > nowMs)
      .map((h) => h.amount),
  )

  // Money set aside for goals stays in the account but is no longer free to spend.
  const savedAmount = sum(state.contributions.map((c) => c.amount))

  const availableBalance = currentBalance - reservedAmount - heldAmount - savedAmount

  // End date is inclusive, and the floor of 1 prevents dividing by zero.
  const remainingDays = Math.max(1, daysBetween(todayLocal, payCycle.endDate) + 1)

  const spentToday = sum(
    counted
      .filter((t) => t.date === todayLocal && isDiscretionary(t))
      .map(spendEffect),
  )

  // Add today's spending back so the allowance is fixed at the start of the day
  // and does not shrink as the day goes on.
  const startOfDayAvailable = availableBalance + spentToday
  const dailyAllowance = Math.max(
    0,
    Math.floor(startOfDayAvailable / remainingDays),
  )
  const remainingToday = dailyAllowance - spentToday

  const totalSpent = sum(
    counted
      .filter((t) => t.date >= payCycle.startDate && t.date <= payCycle.endDate)
      .map(spendEffect),
  )

  return {
    currentBalance,
    reservedAmount,
    heldAmount,
    savedAmount,
    availableBalance,
    remainingDays,
    dailyAllowance,
    spentToday,
    remainingToday,
    totalSpent,
  }
}
