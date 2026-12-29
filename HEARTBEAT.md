# HEARTBEAT.md

Heartbeat: what to check periodically.

- Skeleton divergences from the hash map.
- Database ready state and schema completeness.
- Mission watchdog: no live event waiting past its retry budget.
- Alert volume and session registry sweep.
- Mission heartbeat: one microtask piston per beat in intelligence
  cycle order, six pistons to a ring, state in
  `hooks/state/mission-heartbeat.json` after every advance. Known,
  to discover and allowed read-only are declared for the current
  piston; three consecutive arm failures halt the machine outside
  normal bounds and declare why. The owner starts, stops, ticks or
  runs a whole ring through the mission control backend; no surface
  needs to be open for the machine to move. Every start and piston
  announces a message with the arm, known, to discover, allowed
  read-only and predict; a ring run announces all six arms in one
  message. The mission surface arms and sends the first message
  and sends later pistons on the armed monitor; the reply marker
  only acknowledges, never duplicates a step. Delivery is declared
  awaiting surface, pushed to surface, or acknowledged. Record:
  called by the owner at ring 25, cycle 146; closed ring 26 at
  cycle 162 with zero consecutive arm errors and stood ready at
  ring 27, piston 1 of 6, when the application was closed by
  hand. Pausing is closing: the state stays written, and a
  restart resumes from the declared ring and piston without
  losing a cycle or duplicating a message.
- Metrics are measured, never estimated: every completed ring
  records wall time end to end, arm time, idle time, piston
  intervals and errors; every message records whether it was
  delivered, acknowledged, or superseded undelivered or
  unacknowledged while the surface was closed, with delivery and
  acknowledgement lag. A bounded run to a target ring stops by
  itself at that ring and declares completed. The message moves
  deterministically with the cycle: ten passes hold one path and
  heading, the boundary turns the heading 137 degrees and
  declares the curve turn, and each path advances one
  specialization station of forty-three for the judgment to use
  first. Each path carries one hypothesis about a named organ,
  rotating for coverage; the passes collect evidence for and
  against it, the judgment tries to disprove it, and the last
  pass owes the verdict. The continue marker never changes.
  At the last pass the machine also alters code in one small
  verified batch, family rotated by the specialization
  station, one file only, original restored on failed
  verification, focused test owed before publish; a clean
  rotation declares clean. Arms stay read-only, improvement
  is the declared exception, and the owner approves anything
  irreversible and every publish.
- The mission tabs launch together when the institute starts:
  four external tabs and one internal tab are registered on the
  one core at boot, before any surface opens, declared by
  launched_on_boot with external and internal counts.
- Emergency stop is industrial and latching. The red stop button in
  the Ask AI header is idle and disabled while nothing is running and activates by
  itself when a run is happening, heartbeat or panel work, showing
  the cycle it would stop; active, one press on the round red button first sends and records a pre-stop warning output naming the ring, piston, cycle, path and station held, then latches: it cancels
  the work in the panel, stops the heartbeat at once, disarms the
  mission monitor, and records the same stop notice for every open
  tab on the one core, at most four external and one internal, with
  recipients declared by kind and slot. While latched, start, tick,
  ring run and bounded run advance nothing, no code improvement
  runs, and closing and reopening the application does not resume
  the machine: the latch is written in the scanner state and
  survives restart, unlike a plain close, which pauses and
  resumes. Reset is a deliberate second act, separate from start,
  and reset never restarts the machine; after reset it stays
  stopped until the owner starts it again. The stop message ends
  with the stop marker, never the continue marker.
  Pressing the active stop swaps the content below the Ask AI
  header for an emergency panel: alarm banner first, one central
  red stop button, first-out source and time, ring and cycle, the
  external four and internal one tab slots with the stop notice
  recorded per slot, and the safe-state checklist. Acknowledge
  silences the alarm only and never clears the latch; reset is
  two outputs: the first press sends and records a SURE? request
  while the stop stays latched, the second press sends and
  records the reset confirmation and never restarts; returning to chat hides the panel and changes nothing
  latched.

  The emergency panel carries three round controls side by side,
  green, yellow and red. Green continue/start resumes a paused
  machine from the same ring, piston and cycle, or starts a stopped
  one, and never overrides a latched stop. Yellow pause holds a
  running machine at its place without latching: no piston advances
  and no code improves while paused, the pause is written in the
  scanner state and survives closing and reopening; a pre-pause
  warning output naming the place held is sent and recorded
  before the pause, then the pause message ends with the pause
  marker. A plain stop does the same: pre-stop warning first,
  stopped message second. Every warning and confirmation is a
  recorded notice with its own sequence, delivered to the
  supervision conversation and recorded for the four external
  and one internal tabs, so the run is never lost between
  outputs. Red stop latches from running
  or paused alike. While running, green is disabled as already
  continuing and yellow is live; while paused, yellow is held and
  green is live; while latched, green and yellow are dead until the
  deliberate reset, and reset still never restarts by itself.

- Cinema review mission: at the declared cycle the machine is told
  to save what the path built into `MEMORY.md` through the governed
  memory path, then prove the save by reading the document back and
  comparing its hash, and display the document. The swap test asks
  for alteration of the institute's own root files during the run,
  one file per pass, supervised in third person from the booth;
  goals in `workspace/goals/` hold what was built so a swap never
  loses it.

## Cinema review passes
- Cinema pass 1 (seat): watch this file operate as written, from the seat, before changing it.
- Cinema pass 2 (booth): watch the operator watch this file, in third person, and name one quality to change.
- Cinema pass 3 (color): rewind fast, act forward in color, keep the change only when the next cycle proves it.
- Cinema pass 4 (chat): this swap was proved in the supervision chat, one file at a time, marker answered before the next file moved.
