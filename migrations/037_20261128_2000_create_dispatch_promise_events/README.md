# create_dispatch_promise_events

ST-383.1 (ES-383). The on-time delivery rate follows the cohort of expired promises, so it needs to know what was promised at the time, not the window `dispatches` holds today: a delivery rescheduled after its promise expired must still count as a missed promise.

**`dispatch_promise_events`** is the append-only history: one `promised` row for each window the customer was committed to, and at most one `cancelled` row. `source` says which operation wrote it and `requested_by` who asked for the change, `NULL` when that is not known (a cancellation does not record it today).

**Eligibility rules** (view `dispatch_measured_promises`, one row per promised delivery):
1. The promise starts when the coordinator approves it, even if the email fails.
2. A change made on or before the end of the promise in force replaces it, whoever asked for it.
3. A change made after that end does not: the expired promise stays the measured one (`replaced_after_expiry`). Each delivery counts once.
4. A cancellation on or before the end of the measured promise leaves it out (`excluded_by_cancellation`); a later one does not.

The view does not say whether the delivery was on time; that is the closing of the delivery against `window_start`/`window_end`. Only deliveries (`delivery` type) are recorded.

**Backfill:** rebuilt from `dispatch_events` (approvals and cancellations) and `dispatch_reschedules`, marked `reconstructed = TRUE`. Running it again adds nothing. When there is no approval before the first reschedule, the replaced window is taken as the first promise (`previous_window`), starting at the first notice or at the creation of the dispatch.

**What cannot be rebuilt** (no row, or an incomplete history; nothing is invented):
- Deliveries with no logged approval and no reschedule, even if they have a window today.
- Window changes that left no log of their own: stops moved when another customer rescheduled into their batch.
- Who asked for a past cancellation.

To list the notified deliveries with no history:

```sql
SELECT d.dispatch_id
  FROM dispatches d
  JOIN dispatch_types t ON t.dispatch_type_id = d.dispatch_type_id AND t.name = 'delivery'
 WHERE d.promise_notified_at IS NOT NULL
   AND NOT EXISTS (SELECT 1 FROM dispatch_promise_events e WHERE e.dispatch_id = d.dispatch_id);
```

**Deploy order:** apply this migration before the backend that writes the history. Promises approved or changed between both steps are not recorded, so deploy the backend right after the migration.

**`down.sql` is destructive:** it drops the history. A later re-apply rebuilds only what the old logs can tell.
