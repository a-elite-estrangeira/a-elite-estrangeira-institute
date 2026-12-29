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
  awaiting surface, pushed to surface, or acknowledged.
