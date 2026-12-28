# Scheduling and Watching

**Key judgment:** Time and change are declared, not hidden in code: heartbeat and cron declarations form the map, content hash forms the watch, and a stalled mission is re-sent within a bounded budget or declared.

First, the periodic declaration. `HEARTBEAT.md` declares what to check periodically: skeleton divergences from the hash map, database ready state and schema completeness, the mission watchdog retry budget, alert volume and the session registry sweep.

Second, the schedule declaration. `workspace/cron.d/` declares schedules by cadence (secondly to yearly, runonce): the skeleton hash scan, the alert and registry sweeps and the daily memory-log reading are declared there. `workspace/system-cron.d/` is the same ring for system schedules, and empty cadences keep their place. The tension is explicit: the code remains the owner of each timer, and the declaration is the map. A map that drifts from its timers misleads with authority, so the declaration must be audited against the code it describes.

Third, the watch. Watching is by content hash: the filesystem watch maps the skeleton to SHA-256, rescans on its declared cadence and declares created, changed and removed files. Change is known by content, never by modification date.

Fourth, the stall rule. A mission event that gets no answer is re-sent as the same step by the watchdog, with a bounded retry budget; a stall is declared, never silent.

**Confidence and gaps:** High confidence in the declaration model and the hash watch as stated. The gap is map-to-timer conformance: whether every declared cadence matches a living timer — owner: the operator, who audits declaration against code.
