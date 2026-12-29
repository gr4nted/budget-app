import type { IsoTimestamp, Sen, WishlistHold } from '../types'

export interface SplitHolds {
  /** Still inside the 24 hours. The money is set aside. */
  active: WishlistHold[]
  /** The 24 hours have passed and no decision was made. The money is no longer set aside. */
  ready: WishlistHold[]
  /** Already decided: bought, skipped, or moved to a goal. Newest first. */
  resolved: WishlistHold[]
}

export function splitHolds(holds: WishlistHold[], nowIso: IsoTimestamp): SplitHolds {
  const nowMs = Date.parse(nowIso)
  const open = holds.filter((h) => h.status === 'holding')
  return {
    active: open.filter((h) => Date.parse(h.expiresAt) > nowMs).sort((a, b) => a.expiresAt.localeCompare(b.expiresAt)),
    ready: open.filter((h) => Date.parse(h.expiresAt) <= nowMs).sort((a, b) => a.expiresAt.localeCompare(b.expiresAt)),
    resolved: holds.filter((h) => h.status !== 'holding').sort((a, b) => b.createdAt.localeCompare(a.createdAt)),
  }
}

/** Whole hours left, rounded up, never below 1 while the hold is still active. */
export function hoursLeft(hold: WishlistHold, nowIso: IsoTimestamp): number {
  return Math.max(1, Math.ceil((Date.parse(hold.expiresAt) - Date.parse(nowIso)) / 3_600_000))
}

/** Money you chose not to spend, whether skipped outright or moved into a goal. */
export function amountNotSpent(holds: WishlistHold[]): Sen {
  return holds
    .filter((h) => h.status === 'skipped' || h.status === 'skipped_to_goal')
    .reduce((total, h) => total + h.amount, 0)
}
