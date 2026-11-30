# create_dispatch_incident_facts

ST-385.1 (ES-385). The rate of deliveries with an incident needs to know which incidents happened during execution, once each,
with their cause and severity. `dispatch_incidents` mixes them with incidents recorded outside execution.

**Rules (deliveries only)**
- Execution starts the first time the delivery goes `in_transit` (not when the route departs). Without that event the delivery is
  not in the cohort; nothing is rebuilt.
- A valid incident is recorded while the delivery is `in_transit`, at or after that instant, whether or not its reason consumes
  an attempt. Final review not approved and reschedules recorded outside execution get no fact.
- One fact per incident id. A vehicle failure linked to the incident adds no event. Two different reports are two events of one
  delivery; nothing is merged by similarity.
- Causal class lives in `incident_reasons.causal_class`: absent or rejecting customer → `customer`, damaged product → `product`,
  the rest and new reasons → `other` (not confirmed). `vehicle` only when a valid mechanical breakdown is linked; `dispatch`
  exists but no reason is assigned to it. Class, severity and attempt flag are frozen with the fact.

**Objects:** `incident_reasons.causal_class`, table `dispatch_incident_facts` (filled by a trigger, no backend change needed) and
views `dispatch_execution_starts` and `dispatch_execution_incidents`.

**Existing data:** only the driver's reports whose history shows `in_transit` → `incident` are rebuilt (`reconstructed = TRUE`),
with the catalog of the day of the migration.

**`down.sql` is destructive:** it drops the facts and the causal classes.
