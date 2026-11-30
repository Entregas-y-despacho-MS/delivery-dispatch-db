# create_kpi_rules_and_cutoff_history

ST-388.1 (ES-388). The seven management indicators need targets, limits and alerts with a validity period, an author and a reason, so that a past date keeps the rule that applied then.

**Tables:** `kpis` (the seven indicators, with fixed code, direction and unit, seeded without any target), `kpi_rule_versions` (versions of the global rule and of zone exceptions), `kpi_rule_editors` (who may edit the rules of one indicator) and `route_cutoff_time_versions` (history of the `route_cutoff_time` setting).

**Rules enforced by the database**
- Precedence: the exception of the zone, else the global rule; `kpi_rule_in_force(code, zone, day)` returns it. No row means the indicator is only informative. For a past period, ask for its last day.
- Validity in Bolivia days, `[valid_from, valid_to)`, no overlap per indicator and scope, never starting or closing in the past.
- A new version closes the open one of its scope and records it in `previous_version_id`. A version replaced before its first day keeps an empty range: it stays in the history and never applies. A version cannot start before the open one.
- Retiring a rule is closing it (`valid_to`, `closed_by`, `closed_at`, `close_reason`) without a replacement; it is the only update allowed, once. Versions are not deleted.
- The critical limit is on the worse side of the target (or equal to it, with no warning band); percentages go from 0 to 100; a zone exception needs a justification.

**Not enforced here:** who may write. The administrator and root edit every indicator; a coordinator or supervisor only the ones granted in `kpi_rule_editors`. The backend checks it, with the role of the moment. No existing permission over `settings` changes.

**Cutoff history:** the value in force stays in `settings`; nothing changes in how it is read or written. Earlier changes cannot be rebuilt: the first row is the value found, `reconstructed = TRUE`.

`btree_gist` (a trusted extension of PostgreSQL) is created for the no-overlap constraint.

**`down.sql` is destructive:** it drops the rules, the permissions and the cutoff history.
