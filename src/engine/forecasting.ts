import type { BudgetSnapshot, LocalDate, Sen, Transaction } from '../types'
import { addDays, daysBetween, isWeekend } from '../utils/dates'
import { isDiscretionary, spendEffect, sum } from './transactionMath'

export interface Forecast {
    avgDaily7: Sen
    avgDaily14: Sen
    weekdayAvg: Sen
    weekendAvg: Sen
    /** Expected discretionary spending from now until the end of the cycle. */
    projectedRemainingSpend: Sen
    /** Available money at the end of the cycle if spending continues at the 7-day average. */
    projectedEndAvailable: Sen
    onTrack: boolean
}

/** Discretionary spending for each of the `windowDays` full days before today. */
function dailyTotals(
    transactions: Transaction[],
    todayLocal: LocalDate,
    windowDays: number,
): { date: LocalDate; total: Sen }[] {
    const totals = new Map<LocalDate, Sen>()
    for (let i = 1; i <= windowDays; i++) totals.set(addDays(todayLocal, -i), 0)

    for (const tx of transactions) {
        if (!isDiscretionary(tx) || !totals.has(tx.date)) continue
        totals.set(tx.date, totals.get(tx.date)! + spendEffect(tx))
    }
    return [...totals].map(([date, total]) => ({ date, total }))
}

function average(values: Sen[]): Sen {
    return values.length === 0 ? 0 : Math.floor(sum(values) / values.length)
}

/**
 * Uses full days before today only, so a half-finished day does not drag the average down.
 * A new user with 3 days of history is averaged over 3 days, not padded with zeros.
 */
export function calculateForecast(
    transactions: Transaction[],
    snapshot: BudgetSnapshot,
    todayLocal: LocalDate,
): Forecast {
    const earliest = transactions.reduce<LocalDate | null>(
        (min, t) => (min === null || t.date < min ? t.date : min),
        null,
    )
    const historyDays = earliest === null ? 0 : Math.max(0, daysBetween(earliest, todayLocal))

    const days7 = dailyTotals(transactions, todayLocal, Math.min(7, historyDays))
    const days14 = dailyTotals(transactions, todayLocal, Math.min(14, historyDays))

    const avgDaily7 = average(days7.map((d) => d.total))
    const avgDaily14 = average(days14.map((d) => d.total))
    const weekdayAvg = average(days14.filter((d) => !isWeekend(d.date)).map((d) => d.total))
    const weekendAvg = average(days14.filter((d) => isWeekend(d.date)).map((d) => d.total))

    // Today is partly spent already, so only the unspent part of a typical day is still to come.
    const todayRemainder = Math.max(0, avgDaily7 - snapshot.spentToday)
    const futureDays = snapshot.remainingDays - 1
    const projectedRemainingSpend = todayRemainder + avgDaily7 * futureDays
    const projectedEndAvailable = snapshot.availableBalance - projectedRemainingSpend

    return {
        avgDaily7,
        avgDaily14,
        weekdayAvg,
        weekendAvg,
        projectedRemainingSpend,
        projectedEndAvailable,
        onTrack: projectedEndAvailable >= 0,
    }
}