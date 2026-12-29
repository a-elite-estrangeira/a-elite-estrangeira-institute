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
