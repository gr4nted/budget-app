# Financial Rules

All money is integer sen (MYR). All dates are local `YYYY-MM-DD` (Asia/Kuala_Lumpur).
The engine never calls `new Date()`; callers pass `todayLocal` and `nowIso`.

## Definitions
- **Account balance** = sum of opening balances + income + refunds - expenses.
- **Reserved** = sum of `Commitment.amount` where status = `upcoming` and dueDate <= cycle endDate.
- **Held** = sum of `WishlistHold.amount` where status = `holding` and expiresAt > now.
- **Available** = balance - reserved - held.
- **Remaining days** = max(1, daysBetween(todayLocal, cycle.endDate) + 1). The cycle end date is inclusive, and the floor of 1 prevents divide-by-zero.
- **Spent today** = expenses minus refunds dated `todayLocal`.
- **Daily allowance (start of day)** = floor((available + spentToday) / remainingDays), minimum 0.
- **Remaining today** = dailyAllowance - spentToday (may be negative = overspent).
- **Savings** = money deliberately allocated to goals (detailed in Week 4).

## Rules
1. Rounding: always `Math.floor` on division, so the app never over-promises.
2. Pay cycles have user-chosen start and end dates, so allowance and irregular income both work.
3. Refunds reduce spending in their category and are not counted as income.
4. Expenses and income dated outside the current cycle do not affect cycle spending, but do affect balance.
5. A hold reserves money for 24 hours. When it expires or is skipped, the money returns to available.
6. Guardrails inform and never block a purchase.
7. Single account in the MVP. Transfers between accounts are out of scope until later.
8. No pending/uncleared transactions in the MVP.
9. Transactions dated after `todayLocal` are ignored until their day arrives.
10. An expense that pays a commitment carries `commitmentId`. It lowers balance but is not discretionary: it never counts toward `spentToday` or the forecast, and it still counts in cycle `totalSpent`.
11. A hold is active while `status = 'holding'` and `expiresAt` is later than `nowIso`. Expiry needs no stored status.
12. Forecasts average only full days before today, over the history that exists (up to 7 or 14 days).