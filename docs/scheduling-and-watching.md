# Scheduling and Watching

Time and change are declared, not hidden in code.

- `HEARTBEAT.md` declares what to check periodically:
  skeleton divergences from the hash map, database ready
  state and schema completeness, the mission watchdog
  retry budget, alert volume and the session registry sweep.
- `workspace/cron.d/` declares schedules by cadence
  (secondly to yearly, runonce): the skeleton hash scan,
  the alert and registry sweeps and the daily memory-log
  reading are declared there. The code remains the owner
  of each timer; the declaration is the map.
- `workspace/system-cron.d/` is the same ring for system
  schedules. Empty cadences keep their place.
- Watching is by content hash: the filesystem watch maps
  the skeleton to SHA-256, rescans on its declared cadence
  and declares created, changed and removed files. Change
  is known by content, never by modification date.
- A mission event that gets no answer is re-sent as the
  same step by the watchdog, with a bounded retry budget;
  a stall is declared, never silent.
