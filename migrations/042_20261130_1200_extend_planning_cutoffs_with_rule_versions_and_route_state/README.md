# extend_planning_cutoffs_with_rule_versions_and_route_state

ST-384.1 (ES-384, HU «share of eligible dispatches with a confirmed route at the cutoff»). The cutoff snapshot built in `033` (ST-302.2) must freeze, besides the universe, **which rules ran** and **which dispatches already had a confirmed route at that instant**, so a later recalculation of the past reproduces exactly the frozen universe.

**`planning_cutoffs`** gets `snapshot_at` (instant the state was read, never before `cutoff_at`), `route_cutoff_time_version_id` (FK to `route_cutoff_time_versions`, from `039`: the cutoff time that ruled), `eligibility_rule_version` and `eligibility_window_minutes` (the rule and the parameter the backend applied). The four are all filled or all `NULL` (`chk_planning_cutoffs_rule_snapshot`).

**`planning_cutoff_dispatches`** gets `route_confirmed_at_cutoff` and `confirmed_manifest_id` (FK to `route_manifests`). `route_batch_id` and `route_version` become nullable, always together (`chk_planning_cutoff_dispatches_batch_pair`): an eligible dispatch with no batch is exactly the demand that would leave without a route, and it must be able to enter the universe. `route_confirmed_at_cutoff` is `TRUE` exactly when `confirmed_manifest_id` is set (`chk_planning_cutoff_dispatches_confirmed_route`).

**Trigger `trg_planning_cutoff_dispatches_check_route_state`** (on insert) covers what a `CHECK` cannot see:
- a versioned cutoff must say, for every dispatch, whether it had a confirmed route (`TRUE` or `FALSE`, never `NULL`);
- `TRUE` needs a manifest and must point to a `confirmed` manifest created no later than `cutoff_at`, of the same batch the row carries (`route_batch_id`) and of the same operating day (`shift_date`) as the cutoff, that lists that dispatch as a `planned` stop (the stops of a manifest never change, so this does not depend on when the row is inserted);
- a cutoff without versions (legacy) cannot carry route state.

**Existing rows:** untouched (`ADD COLUMN` does not fire the append-only trigger). Every cutoff and dispatch row from before this migration keeps `NULL` in the new columns, which reads as **unknown (N/D)**. There is deliberately **no backfill**: the cutoff time and the eligibility rule of those cutoffs, and whether each dispatch had a confirmed route, cannot be rebuilt from today's settings or statuses. The history gap is therefore explicit and queryable (`snapshot_at IS NULL`).

**Backend impact:** the current writer (ST-302.2) does not fill the new columns, so its new cutoffs are stored as not versioned (N/D) until ST-2.2 writes them. Nothing breaks in the meantime.

**Immutability** is unchanged: `UPDATE` stays blocked, `DELETE` only with `app.allow_event_purge = 'on'`.

**`up.sql`** is idempotent (`ADD COLUMN IF NOT EXISTS`, guarded constraints, `CREATE OR REPLACE`, `DROP TRIGGER IF EXISTS`). **`down.sql`** drops the trigger, constraints and columns (the data in the new columns is lost); `NOT NULL` returns on the two batch columns only if no row without a batch was stored, otherwise they stay nullable and a notice is raised.
