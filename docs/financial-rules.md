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
## Savings goals

- Money put into a goal is set aside. It does not change the account balance, so it can never be spent twice.
- available = balance - reserved commitments - cooling-off holds - saved in goals.
- Withdrawing from a goal gives the money back. A goal can only be withdrawn from up to what it holds.
- Deleting a goal deletes its contributions in the same database transaction, so the money returns to available.
- A completion estimate needs at least 7 days of saving history; before that no estimate or on-track verdict is shown.

## Budgets

- One budget per expense category per pay cycle.
- Status: ok below 80% used, warning from 80% up to the limit, over once spending is above the limit.
- Spending counts expenses minus refunds dated inside the cycle and not after today.

## Pay cycles

- A cycle has a start date, an end date (inclusive) and optional income. The balance carries over between cycles; a new cycle only changes how many days the balance is spread across.
- Starting a cycle while another is still running shortens the running one to end the day before. Cycles never overlap.
- A new cycle must start after the latest cycle's start date.
- Allowance entered when starting a cycle is recorded as income dated the cycle's first day, and counts from that day.

## Bills and recurring commitments

- A recurring bill is a template. Each due date inside the current cycle becomes its own commitment (id = template id + due date), so generating twice never duplicates.
- Unpaid commitments are reserved if due on or before the cycle end. Paid and skipped ones are history and are never regenerated.
- Pausing or deleting a template removes its unpaid commitments. Editing it updates them.
- Monthly and yearly dates count from the first due date, so a bill due on the 31st falls on the last day of shorter months and returns to the 31st.
- Paying a bill records an expense dated today, linked to the bill, which is not counted as discretionary spending.

## Purchase check and Cool-Off Vault

- Parking an item sets its amount aside for 24 hours (a hold). A hold cannot be larger than the money available, so the same money is never promised twice.
- After 24 hours the money is released automatically. The item stays in the vault as "ready to decide" until you choose.
- Three outcomes: buy it (records an expense today in the item's category), skip it (records nothing), or move the money into a savings goal. Each happens together with the hold ending, or not at all, and a hold can only be resolved once.
- Moving to a goal needs the money to be genuinely free: an active hold already counts as set aside, an expired one needs enough available balance.
- The impulse guardrail only informs. It warns about a new expense dated today that is over 30% of available money, over 2 days of allowance, or more than is available. Past purchases and edits never trigger it, and "Save anyway" always works.

## Insights and alerts

- Insights are observations computed from real data each time; nothing is stored. They are ranked alert, warning, info, good.
- Alerts: an overdue bill, a category over its budget, or a forecast that runs out of money before the cycle ends.
- Warnings: a bill due within 3 days, a budget at 80% or more, a goal behind the pace its target date needs, and daily spending up on last week.
- Week-on-week compares the 7 full days before today with the 7 before that. Today is left out, bill payments are left out, and refunds are netted off.
- A change only counts if it is at least 25% and at least RM20, and it needs 14 days of history. A category with no spending the week before is not compared.
- Home shows the three most urgent insights; the Insights page shows all of them and the week-on-week table.

## Forecasting methods

- Three estimates of your typical day, each projected over the days left in the cycle. They show a range, not one answer.
- Rolling average: the plain average of up to the last 7 full days. It matches the "End of cycle" figure that was already on Home.
- Weighted average: the same window, but newer days count more (the newest day has the most weight).
- Linear trend: a straight line through up to the last 14 days, extended forward. It needs at least 7 days of history, and spending never goes below zero.
- History is the number of days between your first transaction and today. With none, no forecast is shown.
- Today is left out of the history. For today itself, only what is still to come counts: a typical day minus what you have already spent, never below zero.
- Bill payments are left out of daily spending because upcoming bills are already set aside. Refunds are netted off.
- Each estimate says whether you end the cycle with money left, and the first day your available money would run out.
- The trend note says rising or falling when the weekly change is at least 25% of the average day; otherwise it says steady.

## Analytics

- Spending is net of refunds. Bill payments are left out by default, to match the forecast and insights, and a checkbox on the Analytics screen includes them.
- Income is shown separately and is never subtracted from spending.
- Transactions dated after today are never charted.
- The date range (this cycle, 7, 30 or 90 days) scopes the totals, the daily chart and the category chart. It starts at your first transaction, so a short history is not padded with empty days. A cycle under a week old opens on 30 days.
- Weekly spending covers the last 8 Monday-to-Sunday weeks and monthly income and spending the last 6 calendar months. The current week and month are marked as still running.
- "Per day" divides spending by every day in the range, quiet days included.
- This cycle against last cycle compares running totals by day of the cycle. The earlier cycle is the most recent one that ended before this one began, and the comparison stops at today's day of the cycle.
- Every chart has a "View as table" so each number can be read without hovering.

## Financial health indicators

- Five separate measures, each with a status of good, watch, concern or unknown. There is deliberately no combined score: one number would hide which part needs attention, and the weights would be a guess.
- Unknown means too early to judge. It is never counted as a problem.
- Spending consistency: the spread of daily spending (standard deviation) over the last 14 full days, at least 7 days of history needed. Steady if the spread is no more than the average day, otherwise uneven. It never goes above "watch". Bill payments are left out.
- Budget adherence: this cycle's budgets only. Good if none has reached 80% of its limit, watch if some are at 80% or more or a minority are over, concern if half or more are over.
- Savings progress: percent saved across all goals (savings beyond a goal's target are not counted). Goals are judged on pace only once there is a week of saving and a target date. Watch if some judged goals are behind, concern if all of them are.
- Bill coverage: balance less holds and goal savings, compared with the bills still due by the end of the cycle. Good at 1.5 times the bills or more, watch from 1 to under 1.5, concern below 1. An overdue bill makes an otherwise good result a watch.
- Projected cash position: the three forecast methods. Good if all end the cycle with money, watch if some run out, concern if all do.

## Input checks and limits

- Every route into the database (forms, setup, import) uses the same limits: amounts above zero and up to RM10,000,000; names up to 100 characters, categories 50, descriptions 300; dates between 2000-01-01 and 2100-12-31. Text is trimmed.
- Saving a transaction never silently fails the user's intent: the form warns about a likely duplicate (same type, amount, category, date and description), a date more than a year ahead or behind, or a date before this cycle starts. These are warnings with "Save anyway", never blocks. Date warnings only apply to new transactions or a changed date, so editing the note on an old one stays quiet.
- A refund larger than the spending in its category leaves that category at zero (never negative) and still raises the balance.
- A bill payment is not discretionary spending: it uses money that was already reserved, so paying a bill never changes the daily allowance.
- Deleting an old transaction changes the balance, so it changes the allowance of the current cycle.

## Backups

- A backup is accepted only if the whole file is valid: no duplicate ids, every transaction points to an existing account, every contribution to an existing goal, every budget to an existing cycle, and any saved profile is valid. A bad file changes nothing.
- Restoring or erasing first downloads a safety copy of the current data.
- The backup id stays `budget-app`, version 1, so older backups keep working.

## Cloud sync

- The device is the source of truth. The cloud is a synchronised copy of the same records, and the app works fully without it.
- Edits are noticed by comparing a fingerprint of each record with the one saved at the last sync, after every change. The edit time recorded is the time of the edit, even when the device is offline for days.
- Deleting a record leaves a marker (tombstone) so the deletion reaches other devices. Markers are kept.
- Two devices editing the same record: the newest edit wins. An exact tie goes to the higher device id, so every device reaches the same answer. A newer edit after a deletion brings the record back.
- Two separate budgets (this device and the cloud both already have one) are never merged. The person chooses; choosing the cloud copy downloads a backup of this device first, and nothing is changed before then.
- Only these records sync: accounts, transactions, bills, repeating bills, holds, budgets, pay cycles, goals, goal contributions and the profile. Device-only settings never do.
- Records from the cloud are checked with the same rules as anything typed in (limits, valid dates, positive amounts). One that fails is skipped and counted, never stored.
- The balance and the daily allowance are always calculated from the records, never synced, so devices cannot disagree about them.
- Erase and restore, while signed in, are edits of every record: they reach the cloud and the other devices.
