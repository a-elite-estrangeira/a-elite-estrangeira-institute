# Automation Authority

Automation authority is tiered: classification, severity, enrichment, correlation and export run without a human; critical revocation runs under pre-authorization; incident declaration, external notification, legal hold and mode change require a human. Every automated action is logged, reversible where reversal is possible, and measured for false positives, so speed never outruns audit.

Moderate to high confidence. The authority tiers, catalog counts, operator commands and database rules are stated as operating behavior with verification after each action; confidence is lower where behavior depends on external surfaces that can change without notice. Gaps: no false-positive rate is recorded in this document, and future items named below are not built yet. Owner: the owner.

What runs automatically, what needs pre-authorization, and what requires a human.

Automated without human: classification, severity, enrichment, correlation, export.
Automated with pre-authorization: revocation request for critical severity.
Human required: incident declaration, external notification, legal hold, mode change.

Every automated action is logged, reversible where the action allows reversal, and measured for false positives.

Interface and automation decisions run server-side in Elixir; the client only sends intent, and app.js is the only client script file.

## Surface Automation

Every website the institute opens is a machine to be operated, not a page to be looked at.

- Sense first: before acting, map the surface. Which surface it is (mission control, telegram, institute page), what is loaded and visible, and how many elements exist in how many types (buttons, links, inputs, forms, dialogs, tabs, menus, grids, trees and the rest of the element taxonomy). Mission Mode reports this map when it starts, on any surface.
- Act by element, not by pixel: target elements by role, label and state, the way an operator reads the screen. Coordinates are the last resort.
- Verify after acting: read the surface again and confirm the state changed as intended before claiming success. A click without a verified effect is not done.
- Events carry their parameters in the message itself when no operator is on the other side, so a surface can run a saved sequence with itself and report each step.
- Saved events live in their own tab: run, edit or delete. Starting a mode shows only the zeroed setup.
- One build at a time: hold while a build runs, monitor to completion, then test on the reopened application.

## Operating cycle

Every surface and module in the institute works the same five
phases, with a check between each phase and the next. No phase
trusts the previous one without verifying it.

1. Planning and Direction: list what is known and what still needs
   to be discovered, and decide how to collect it. A mission setup
   declares objective, known, to discover, marker and max cycles;
   a scan declares what it examines, what it seeks and its limits.
2. Collection: gather from open and closed surfaces alike. The
   operator senses pages and native windows through the element
   catalog; a scan collects only the selected folder; a monitor
   collects answers and directives. Collection reports its gaps:
   what was skipped, unreachable or over a limit is counted, never
   silently dropped.
3. Processing: put the collection into usable form before anyone
   analyzes it. The shadow tree mirrors the native element tree
   with an index and a query cache that invalidates when the
   surface changes; spy output is processed into actionable counts;
   collected files and execution records are normalized and
   deduplicated. A stale element is revalidated or the window is
   reopened; collection that died mid-step is recovered, not
   analyzed as if it were whole.
4. Analysis and Production: see how the processed material fits
   together against the original direction: what is happening, why,
   what may come next and how it affects the operator's interests.
   Cross-checking refuses to count the same source twice; an
   ambiguous match is declared with its ranking instead of guessed;
   uncertainty is stated on the estimative scale, not hidden.
5. Dissemination: deliver the finished analysis back to whoever
   tasked the cycle, without revealing collection sources. A closed
   mission posts its summary and asks for the next question; a
   report or dispatch is produced only from a complete collection
   with verified analysis. A new question starts the cycle again
   at Planning and Direction.

## Microtask arms

The institute senses itself through microtask arms: one read-only
arm per organ, each declaring its phase in the cycle, what is
known, what it goes to discover, and that it is allowed to read
and nothing else. `sense_skeleton` plans and directs from what
the skeleton declares; `collect_filesystem` and
`collect_database` collect; `process_pressure` processes, the
suspension of the house, absorbing load against declared limits
and counting what was shed; `analyze_security` analyzes the
security counters and alert state; `disseminate_tabs` delivers
the mission tab state back to the owner. Every arm report carries
measured milliseconds and a predict: the next arm in cycle order,
its phase and its declared budget, with the basis stated. Predict
never invents a probability; the budget is declared before, the
measurement lands in the report after.

Definitions compose arms the way a catalog composes parts, one
folder per family and a short name that reflects the content:
`hooks/definitions/microtask/` holds `open-ask-ai`, the institute
pulse over every organ, the suspension check, the custody watch
and the mission dissemination check; `hooks/definitions/surface/`
holds the surface missions; `hooks/definitions/magic/` holds the
enchantment table and the ritual of destruction, compassion and
lust: knowledge tests that complement the philosophy declared in
the code of conduct, each judged by a rubric declared before
generation. It is really magic, and nothing more is claimed. A
definition is known, to discover
and allowed in its own text, steps are arms, and the same
surface-event path runs them in real time. An arm with
parameters is refused; an arm outside the catalog is refused.
New arms enter only with a real organ behind them and a
definition that uses them.

Level one is command: "open Ask AI" runs the `open_ask_ai` arm
through the catalog, the panel opens, and the measured
milliseconds are recorded with the run. Level two is context:
the house senses the current surface before offering, so the
offered arm changes with the page — security on the monitoring
and account surfaces, tabs on mission control, database on
career control, pressure on the messaging surfaces, and
`open_ask_ai` elsewhere. Offering never runs an arm; only a
command does, inside the allowed declared for that arm.

Level three is predict: the measured run history on the
current surface names the likely arm before the click. A
prediction needs at least three scored runs on that surface,
a single winner with at least three, and at least sixty
percent of the scored total; a tie predicts nothing. The
warm arm is offered with its basis declared in the open —
score, total, runs and ignores — and warm means prepared,
never executed: one tap confirms, ignoring teaches by
subtracting from that arm's score, and running a different
arm or leaving the surface with the panel open counts as an
ignore. Predict prepares; the owner still commands.

Level four is self-improvement: measured time and error over
the last twenty recorded runs become statistics per arm, and a
lesson becomes a rule with its evidence and effect declared. An
arm with at least two errors whose last run failed is demoted
until a run succeeds: ranked last, never predicted warm, still
runnable by command, and the block is stated in the offer basis
instead of hidden. An arm with at least two runs over its
declared budget is watched and ranked below arms inside budget;
the budget is never loosened to hide slowness. An arm with at
least three clean runs averaging under a quarter of its budget
has its effective budget tightened to twice the measured
average, floored at fifty milliseconds, until measurement says
otherwise. The catalog reorders by measurement — demoted last,
watched below inside-budget, then error rate, then average
milliseconds, then declared order — and the ranked order and
active lesson count are declared on the document. No history
means no lessons and the declared order stands; self-improvement
never invents a measurement, and a success clears the demotion
the failures earned.

## Mission Heartbeat

The heartbeat is the tunnel machine moving on its own inside the
institute: a supervised process that advances one piston per beat,
each piston one microtask arm in intelligence cycle order, six
pistons seating one ring before the next ring begins. It needs no
surface open and no click: known, to discover and allowed
read-only are declared for the current piston, every advance
writes the scanner state to `hooks/state/mission-heartbeat.json`
(ring, piston, cycles, last report, history), and a restart
resumes from the ring and piston the state declares instead of
from zero. The continue marker never completes the mission; it
completes rings. Three consecutive arm failures stop the machine
outside normal bounds with the reason declared, and the owner
starts, stops, ticks one piston or runs a whole ring through the
mission control backend. Arms stay read-only inside the heartbeat:
the machine senses and reports, the owner still approves anything
irreversible.

Every start and every piston also announces a message for the
mission surface: ring, piston, cycle, the arm with its phase,
organ and measured time, detail, known, to discover, allowed
read-only and the predicted next arm. A whole ring run announces
one message with all six arms together instead of six separate
sends. When the mission surface is open, the first message arms
the monitor and sends through the same arm-and-send path as a
manual run; later pistons send on the armed monitor. The reply
marker only acknowledges the message: the heartbeat owns the
advance, so an acknowledgement never sends a duplicate step, and
a stop marker stops the machine as well as the monitor. Delivery
is declared in the backend and on the surface document:
awaiting surface while no surface can receive, pushed to surface
once sent, acknowledged once the reply marker returns. A message
that waited while the surface was closed is delivered when the
surface opens on a running heartbeat, latest report first, with
the full history still in the scanner state.

The first long run is the record the owner called at ring 25,
cycle 146, and the machine kept advancing while the record was
being written: it closed ring 26 at cycle 162 with zero
consecutive arm errors and stood ready at ring 27, piston 1 of
6, when the owner closed the application by hand. Publishing
did not stop the house; the heartbeat kept seating rings while
the milestone was prepared and posted. Across those cycles
every ring sensed the same house and declared it honestly:
skeleton ready with 9 hook definitions, 3 goals and living
memory; 446 files watched with one declared divergence;
database ready with schema 24 of 24; pressure absorbed with
nothing shed; security counters quiet with nothing denied; two
mission tabs on one core with no hop lost. A restart resumes
from the declared ring and piston, so closing the application
pauses the machine without losing a cycle or duplicating a
message.

The mission tabs launch together when the institute starts:
four external tabs and one internal tab are registered on the
one core at boot, before any surface opens, and the snapshot
declares the external and internal counts with launched_on_boot.
Opening a surface reuses those tabs instead of creating the
first ones; a sixth tab is refused by kind.

Routing is declared on the same core. Follow command selects the
screen that last commanded the machine; pinned selects one named
screen until the owner changes it. The live overlay shows all five
screens in front of the owner, external one to four and internal,
each with kind, slot, cycle and delivery sequence, and a click pins
that screen while the follow button returns to the last command. A
screen is bound only when a real surface is attached to it; a
registered screen without that attachment declares
registered_unbound, and routing never claims a message was shown
there. The internal Mission surface binds when it opens. Beside
follow command, split four opens the four external screens as
real frameless windows already positioned one in each corner of
the monitor, like a snapped split, with no title bar, close or
maximize controls on the split windows, so the owner watches the
machine operate on all four at once; the overlay stays in front.
Rotate four is the first saved animation. Its movement lives in
one place, shell animations split rotation: the clockwise corner
order, the swing arc, the timing and the stop and reset state,
with its own tests beside it. The event loop only applies the
declared positions to the real windows, the overlay only carries
the button, and the next animation enters as a sibling in the
same animations home instead of growing the event loop. Rotate
four, beside split four, walks the four windows clockwise
around the corners, top left to top right to bottom right to
bottom left and back, one step every six seconds. Each step
swings inward on an arc with a slight settle, the window
breathing smaller mid-swing and returning to its exact quadrant,
so the four seats rotate like a board without losing their chat,
team or route identity. Pressing rotate again, split four or the
red emergency stop ends the rotation at declared corners.

Each external screen also declares its corner, team and seated
agent: top left and top right form the top team, bottom left and
bottom right form the bottom team, and the internal screen is the
referee. A corner is recognized as a distinct chat only when a
real chat identity is bound to it. The same chat identity bound to
more than one corner is declared duplicate, and an unbound corner
is declared unassigned; four windows showing one conversation are
four mirrors, not four agents. The two-versus-two ping-pong serves
from both top corners to the bottom corners in one recorded round
and returns crossed from bottom to top. It is recorded as live
only when four distinct chat identities are bound; otherwise the
same movement is a rehearsal and says so. Every overlay click
answers on the overlay itself with the action, its delivery and
the measured result, and start and two-versus-two open the
internal Mission surface first, because piston and hop messages
fall in the conversation only while that surface is open; with
it closed the same action is recorded only and says so.

The chat list is read dynamically from the page itself in each
external tab. The operator selects one page target deterministically
by filtered index or exact target id, expands the chat switcher and
the side-chat section through the element catalog, and reports the
window geometry, current row, search filter, archived view and the
new-chat control before acting. Exact element names win over
substring matches. A new side chat is opened one tab at a time only
after the search filter is verified empty; the first message, the
resulting thread identity and the rechecked chat list are the hold
before the next tab pushes. Opening a named chat sets the search
filter, verifies one exact row, clicks it and verifies the thread.
The chat list is also declared to the core as an inventory of main
and side chats, and the overlay shows it beside the seats. The
chair dance manages the four seats one at a time: it removes
one seat, holds, and refuses the next chair until the chat list
is rechecked and the removal is confirmed gone. A side chat
confirms only when it is absent from the rechecked list. The
main chat is not deletable; when its duplicate seats dance, only
the seat is gone and the verdict says so. The dance ends with
every seat removed and declared unassigned, ready for distinct
chats to be bound.

Emergency stop is industrial and latching. The red stop button in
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
silences the alarm only and never clears the latch; reset is two outputs: the first press sends and records a SURE? request while the stop stays latched, the second press sends and records the reset confirmation and never restarts; returning to chat hides the panel and changes nothing
latched.

The emergency panel carries three round controls side by side,
green, yellow and red. Green continue/start resumes a paused
machine from the same ring, piston and cycle, or starts a stopped
one, and never overrides a latched stop. Yellow pause holds a
running machine at its place without latching: no piston advances
and no code improves while paused, the pause is written in the
scanner state and survives closing and reopening, and a pre-pause warning output naming the place held is sent and recorded before the pause, then the pause message ends with the pause marker. A plain stop does the same: pre-stop warning first, stopped message second. Every warning and confirmation is a recorded notice with its own sequence, delivered to the supervision conversation and recorded for the four external and one internal tabs, so the run is never lost between outputs. Red stop latches from running
or paused alike. While running, green is disabled as already
continuing and yellow is live; while paused, yellow is held and
green is live; while latched, green and yellow are dead until the
deliberate reset, and reset still never restarts by itself.

Metrics close the doubts the long run raised. Every completed
ring is timed end to end: wall time from its first piston to its
last, the sum of measured arm time inside it, the idle remainder,
piston interval minimum, maximum and average, and errors seated
in the ring; a ring resumed after a restart declares that its
wall time includes downtime. Every announced message is counted
exactly once as delivered, acknowledged, superseded undelivered
while no surface could receive it, or superseded
unacknowledged, with pending age and delivery and
acknowledgement lag measured from generation. Per arm, runs,
successes, errors, total, average, maximum and last measured
time and budget breaches accumulate across rings. A bounded run
to a target ring advances on the same beat and stops by itself
when that ring seats, declaring completed, so a short test can
prove the whole truth without an open-ended run.

The announced message itself moves deterministically. Ten
cycles form one path; passes one to ten hold the same heading,
and at the boundary the heading turns 137 degrees, the message
declares the curve turn, and a new path begins for the next ten
passes. The turn is a function of the cycle alone, never of the
reply, so a restart lands on the same path, pass and heading it
left. Each path also advances one specialization station of
forty-three, lap after lap, and the message asks for judgment
through that station first, from the report only. Each path
carries one hypothesis, that a named organ is stable, declared
and inside its budget, rotating organ by organ for coverage;
the ten passes collect evidence for and against it, the
judgment tries to disprove it rather than confirm it, and the
last pass owes the path verdict before the curve turns. Ring and
piston still seat the tunnel; path and station steer what the
judgment looks at. The continue marker never changes.

Sensing alone does not evolve the house. At the last pass of
each path the machine also pays one small batch of technical
debt: the specialization station rotates the improvement
family, the scan is deterministic, exactly one file changes,
the change is verified before it is kept and the original is
restored when verification fails. Families are formatting,
nil comparison, empty-string length and text hygiene; a clean
rotation declares clean and changes nothing. The improvement
is named in the message with its file and verification, the
focused test is owed before any publish, and the owner still
approves anything irreversible and every publish. Small
batches on a measured feedback loop evolve faster than rare
large rewrites, and each path leaves the code measurably
better than it found it or declares why it did not.

## Continuous Advance

The five phases run as a continuous advance, not as batches
that stop to assemble. The machine never stops to build the
ring: one piston retracts, the segment seats in that spot, and
the push resumes against the segment just placed. The verified
ring is the support for the next advance.

- Collect one branch, process it, act on it, verify it, and
  let that verification support the next collection. A scan
  processes each file as it is read; a surface run emits each
  verified step as it seats, with a checkpoint that resumes
  from the last verified step instead of re-running the batch.
- Face pressure is the control: collecting without processing
  sinks the surface, acting without collecting heaves it. The
  check between phases is the valve, and the valve itself must
  not become the bottleneck: pressure is regulated atomically,
  never serialized through a single gatekeeper.
- Zero people in the tunnel: the operator stands outside the
  surface, control is cheap and replaceable, the machine stops
  itself outside normal bounds, and a cut wire does not kill
  the advance: a dead server respawns, a failed delivery stays
  queued, a stale surface is dropped instead of served, and a
  step that gets no answer is re-sent as the same step, never
  restarted from zero.
- Shrinking the bore is the other lever: collect only the
  relevant branch, render only what changed, wake only on the
  mutation that matters. Half the diameter is a quarter of
  the material.

Checks and balances: direction is checked against the allowlist
before collection, collection completeness is checked before
processing, processed totals are checked against the analysis, and
dissemination is refused when collection is incomplete or analysis
is unverified.

## Element Catalog

The operator reads every surface through one catalog: 105 element
types in 18 families and 9 axes.

- Roles (37): button, cell, checkbox, column, combobox, container,
  contextmenu, datetime, desktop, form, grip, host, indicator, link,
  list, listitem, menubar, menuitem, numberpicker, picture,
  progressbar, radiobutton, row, scrollbar, separator, slider,
  statusbar, table, tabpage, tabpagelist, text, tittlebar, toolbar,
  tooltip, tree, treeiem, element.
- Technology families: CEF, Delphi, Flex, Java, Mobile, MSAA, Office,
  Qt, RawText, SAP, UIA, Web, Win32, WinForms, WinForms.Core, WPF,
  WPF.Core.
- Axes (9): child, descendant, descendant-or-self, ancestor,
  ancestor-or-self, parent, self, preceding-sibling, following-sibling.
- HTML and input aliases map page markup onto roles; ARIA roles map
  onto the same roles. One taxonomy for institute pages, embedded
  surfaces and native windows.

## Operator Tool

The operator tool is the operator's hand. It senses, acts and
verifies; a click without a verified effect is not done.

- spy: map the current surface by role, with actionable elements,
  names, visibility and rectangles.
- targets / chat_catalog: list page targets with filtered index and
  exact id; select one target, expand its chat switcher and side
  chats, and report dynamic rows, current chat, search filter,
  archived view, window geometry and new-chat control.
- chat_new / chat_send / chat_open: open a new side chat only with
  an empty verified filter, send and verify the thread identity,
  or filter by exact chat name and open the unique row. Each step
  holds for verification before the next tab.
- find / act: locate by role and name, exact name before substring,
  act with a real mouse, then read the surface again and report
  whether it changed.
- path: the ancestor chain of an element, root to target.
- heal: when the exact name fails, ranked candidates by role, name
  tokens and PT/EN synonyms. Ask in one language, find in the other.
- heal_image: ranked template matches on screen by luminance,
  pure standard library, top matches with score, rectangle and
  center; a tie is declared ambiguous instead of guessed. Acting
  on a heal requires a confident match: an ambiguous twin is
  refused and declared, never clicked.
- record / replay: record clicks and keys as event steps; replay
  them with verification after each step.
- watch: live surface diffs while a task runs, no polling by hand.
- desktop / desktop_find / desktop_act / desktop_set: native
  windows through the UIA tree, mirrored in a shadow tree with
  type index and query cache. Find by name or by a nine-axis
  selector (`//listitem[name='a.txt']/following-sibling::listitem`),
  invoke through its pattern, set a value through its value
  pattern with readback, verify, and retry on a stale element.
  Collection is scoped and incremental: windows are listed shallow
  first, only the relevant branch is collected deep, unchanged
  branches are served from a short-lived branch cache keyed by
  window signature, and the node cap is declared per branch, so
  truncation in an irrelevant branch never hides the target.
  A selector anchored on the institute window collects that branch
  deeper, so embedded browser content stays reachable by element.
  Acting invalidates only the acted branch before verification.
- resume_swap: swap the attached resume PDFs ring by ring. The
  external browser window in the signed-in profile is the first
  route, launched by the operator when absent; the embedded
  career surface is the fallback. Each file is validated before
  the surface is touched, uploaded by element through the native
  file dialog, saved, and verified visible after reopening the
  modal before the next ring pushes on it; each verified ring is
  emitted as it lands with route, attempts, recoveries and
  elapsed time. The modal is idempotent to reach: a click
  outside, lost focus or a moved window that closes it mid-ring
  is a declared recoverable deviation, never a break. Recovery
  reopens the modal and resumes from the last verified ring; a
  resume already attached is never uploaded again. Attempts per
  ring are capped and declared. A login or checkpoint surface
  stops the run declared, never bypassed.
- Mission Mode operates the resume swap as a saved event:
  select the full PDF in the internal explorer, drag-and-drop it
  on the external page, save and verify the ring, then select
  and drop the lean PDF the same way. Each step is visible in
  the Ask AI panel, advances only on its verified marker, and
  persists live so a reload resumes the same step; a ring
  already attached is never repeated. When a native drag does
  not deliver, the file-dialog route seats the same ring and
  the method used is declared per ring.
- job_search: search jobs on the external signed-in surface and
  apply, ring by ring. The payload is allowlisted before the
  surface is touched: query, location, filters (date posted,
  experience level, employment type, workplace type, Easy Apply,
  under 10 applicants, sort), limit, profile terms, phase, apply
  and a hard cap of 10 applications per run. The rings are
  configure_filters (fill the conversational search box, submit
  with Enter, open All filters when present and apply each
  configured filter by exact element name, English first with a
  Portuguese fallback; the Easy Apply chip is used outside the
  modal, never a card-level button), search (submit only when
  results are not already showing, so configured filters are not
  reset, and declare the result count), collect (parse job cards
  from element names, deduplicate, rank by profile-term match and
  declare the count) and one apply ring per job. Applying opens
  the card, uses only the Easy Apply route, selects the most
  recently saved resume when a choice is offered, and advances
  Next, Review and Submit application. A question whose answer is
  not proven profile data stops that ring declared, closes the
  modal without sending and moves to the next job; answers are
  never invented. An application counts only when the
  confirmation surface is read back, and each sent ring records
  title, company, time and resume used. A login or checkpoint
  surface stops the run declared, attempts are capped, and a
  click outside that loses the page or modal is a recoverable
  deviation: the ring reopens the surface and resumes.
- Mission Mode operates the job search as a saved event:
  configure_job_filters, search_jobs, collect_jobs and apply_jobs
  as visible steps, each advancing only on its verified report
  and persisting live so a reload resumes the same step. The
  backend exposes the same rings as search_jobs and apply_jobs
  actions with the structured result: filters, jobs, applications,
  rings and times.
- The internal file explorer lists the allowed roots inside the
  application, selects resume PDFs by element in order, and
  persists the selection; the swap uploads that selection when
  present, so file choice does not depend on the native dialog.
  Paths outside the roots and non-PDF or oversized files are
  refused.
- catalog: the full element catalog, no page required.

The same commands are exposed as tools to the operator model, so a
mission can sense, act and verify without disposable scripts.

## Mission Events

- Mission Mode is global: it reports the surface it stands on, the
  element map and whether the operator is loaded, on any surface.
- Event setup starts zeroed: objective, known, to discover,
  marker, max cycles. Nothing inherited, nothing prefilled.
  Undeclared known or to discover is shown as not declared.
- Arming sends step 1. Each answer carrying the marker advances the
  event and sends the next step; a draft in the answer becomes the
  next step's draft. The event runs by itself until it closes.
- Saved events live in their own tab: run, edit, delete.
- With-self surfaces carry the parameters in the message itself; the
  own echo is recognized and the event advances without an operator
  on the other side.
- Watchdog: if an answer does not return in 90 seconds, the event
  declares itself recovering and resends the same step, up to 5
  retries with a visible counter. A stall never kills a mission in
  silence.
- Live persistence: an armed event survives reload, navigation and
  application restart, resuming at the same step. Only an explicit
  stop, a chat reset or a block ends it.
- Dissemination closes the cycle: a closed, blocked or exhausted
  event posts its summary back to the operator and asks for the
  next question; the setup returns and a new direction begins.

## Windows Operation

The same cycle runs on the native desktop: sense through the UIA
tree, act by element, verify on disk.

- Open the file manager at a known folder; find the window by name
  and class before touching anything.
- Create through the interface (ribbon New item, Text Document),
  then confirm the file exists with name, size and timestamp.
- Rename by selecting the item in the UIA tree, F2, type, Enter;
  confirm the new name on disk after each rename.
- Known limits, learned by operating: the Explorer context menu does
  not appear in the UIA tree; ribbon buttons carry no accessible
  name, so coordinates read from a screenshot are the fallback; a
  modal dialog blocks the surface and must be closed first.

## Provisioning

The surface is fixed before it is operated. `tools/provisioning/provision.ps1`
makes a Windows machine deterministic for automation:

- Explorer: file extensions visible, opens at This PC, ribbon
  expanded, same view every run.
- `.txt` association reported, never forced over a user choice, so no
  "Application not found" modal blocks a cycle.
- Operator environment variables guaranteed.
- Visual effects and toasts off: UIA rectangles and screenshots
  settle instantly, nothing steals focus mid-cycle.
- Idempotent: each step checks current state, applies only what
  differs, logs CHANGED or OK. A second run changes nothing.
  Installs nothing, removes nothing, touches no network and no
  startup entries. Every value is per-user and reversible.

Run it, then operate: sense, act, verify on the same map every time.

## Surface Events

A saved event can carry surface steps instead of only a prompt.
The Downloads cycle is the first: open the folder, create a text
document, rename it three times, close the own window.

- Steps are data, executed by the operator tool
  (`surface_run`), never by the panel. Allowed actions only:
  open a known folder, create a text document, rename, close the
  window the event opened. Names are plain `.txt` basenames;
  anything else is rejected before anything runs.
- Sense, act, verify per step: the window is found in the UIA
  tree, the item is selected in the tree and renamed with F2
  typing only the base name (extensions stay untouched), and each
  create and rename is confirmed on disk before the next step.
- The run reports back in the panel: total time, each step with
  its time and verification, and the final file. A failed step
  stops the event and says exactly where.
- Saved events live in the Events tab with Run, Edit and Delete.
  The Downloads cycle is seeded once; deleting it keeps it deleted.

## Installation Image

`tools/iso/` holds the prepared place for a future customized
installation image: an unattended answer file (pt-BR, no
interactive OOBE, local operator account, no stored password)
that calls the provisioning script at first logon, plus the
build and virtual-machine test recipe. No image, binary or secret
ever enters the repository; the provisioning script remains the
intelligence and the image only the vehicle.

## Database Rings

Durable history moves station by station. A station enters the
database only when consultation, deduplication or history is the
real use; ephemeral surface state stays in memory, and the local
append-only record remains the supporting ring during migration.

- Career is the first station. Job postings, applications, stage
  events, questions, current profile answers, answers given per
  application and tracker snapshots are structured tables with
  indexes by lookup use. The schema lives in
  `priv/repo/migrations/career_schema.sql`.
- Before applying, the operator consults current profile answers.
  A years-of-experience answer therefore comes from declared
  history with its basis, not from loose memory. Each application
  records the question, answer, basis and source that were used.
- Contact values are not database history. Phone and current
  location are recorded only as declared, without the value.
- The local JSONL record is written first. Database projection is
  batched once per application and once per tracker snapshot, so
  stage movement never pays a round trip per click. If the database
  is unavailable, the application ring continues on the local
  record and reports the database error declared.
- Semantic suggestion never decides. Exact profile data, exact
  aliases and hard gates remain decisive; similarity may only
  suggest a known answer, family or synonym with its evidence and
  score visible for review.
- Navigation is the second station. Work-surface URLs are recorded
  in real time with surface, timestamp, measured duration, expected
  SLA, SLA result and status. Only work surfaces enter; personal
  browser history does not. User information and fragments are
  removed, sensitive query values are replaced before storage, and
  long identifier path segments are masked. No credential or token
  is stored in a recorded URL.
- Navigation prediction starts from transition history: likely
  next URL, median expected duration and SLA breach rate, with the
  sample size declared. Cold start uses the surface SLA only.
  Similarity may suggest a related route, never replace the
  measured transition evidence.
- The navigation station feeds monitoring in real time. At
  ingestion the full work-surface URL is identified by host, path,
  clean query keys, category, risk score, risk level and signals,
  then crossed with detection before it becomes only a log line.
  Risk at or above the alert threshold, or an SLA breach, opens a
  monitoring alert in the same transaction.
- Institute logs are structured events in the same database:
  surface, level, type, sanitized message, correlation and clean
  context, queryable by monitoring by surface, level and time.
  Secrets and sensitive values are removed before storage.
  Retention is by age per station; alerts and application history
  outlive raw navigation and log detail.
- DwB data does not copy from inside to outside. The only export
  route is the governed dissemination gate after complete
  collection and verified analysis; no free copy, no sensitive
  clipboard, no loose file. Clipboard read/write and web share are
  denied by policy, API responses are no-store, and detection
  state is not written to a loose downloads file.
- The member test prompt runs inside the institute on the client
  local database. Cookie mode is a seven-minute grant: it expires
  automatically, clears its input, and only a new request opens
  another grant. The institute session cookie is seven minutes,
  secure and strict same-site. Cookie values are never echoed to
  chat, logs or database history.
- Administration can lock the client screen, pause the session in
  real time, resume or unlock under control, revoke sessions and
  ban accounts. Locked or paused access returns no protected
  data, and export or copy attempts during lock or pause are
  denied and counted.
- Circuits fail closed: ingress guard, member grant, data query,
  dissemination gate, credential vault and administration block.
  A credential stays inside the client session and the local
  vault boundary; reverse engineering the interface does not turn
  a grant into data export.
- Security KPI counts grants issued and expired, screen locks and
  unlocks, pauses and resumes, copy attempts denied, export gate
  denials and approvals, and administrator blocks, by time and
  surface in the local database.
- Desktop division: the first desktop is our operation and
  administration; the second desktop is the client screen that
  can be locked and paused in real time. Data does not cross
  between desktops except through the governed gate.
- The database is born with the institute. Starting the
  application starts the local listener and instance services
  when they are stopped, in the background: the home opens at
  once, the supporting file ring holds what it can, and database
  stations light up when the database answers ready. Boot state
  is backend state at `GET /api/v1/database` (disabled, starting,
  ready or failed, attempts, measured elapsed time, services
  started); `POST /api/v1/database/actions` with `start` asks
  again. A database that fails to rise is declared there and
  retried a bounded number of times; the application continues
  degraded and never dies silently because of the database. An
  already running database is never started again or taken down,
  and closing the institute leaves the database running, declared
  in the log. Provisioning declares the machine services and
  client by user environment only; no password enters code, log
  or commit.
- Boot also guarantees the whole schema. After the database
  answers ready, every declared station table and index is
  created idempotently when missing and verified present before
  the boot is declared ready; a partial schema is completed in
  the same rise, without touching existing data, and the boot
  state carries tables expected, present, created and missing.
  No station is left disconnected by an absent table.
- Specialization knowledge lives in the same local database,
  not in loose files. Full source bytes, page text and search
  text are stored with a hash per page, so content is proved
  whole after import and never leaves the owner machine;
  only the schema travels. On that corpus the database holds
  a measured term layer: unigrams, bigrams and trigrams with
  document and total frequency, inverse document frequency,
  an intent phase from the five intelligence phases, and an
  opportunity score computed only from measured demand,
  coverage and freshness inside the house, never from an
  invented external volume. Long-tail expansion reads the
  n-grams, autocomplete reads prefixes of terms and of our
  own aggregated queries, neighbors carry co-occurrence and
  pointwise mutual information, and every page carries a
  deterministic TF-IDF vector for exact cosine neighbors.
  A suggestion accepted or ignored is counted, so what errs
  is demoted and what holds earns its place, the same lesson
  rule as the microtask arms. A term frequent in the corpus
  and absent in code is a candidate, not an order: vocabulary
  still enters only with a real source and a production
  caller.
- Catalog actions tunnel to the database. Each operator action
  (spy, find, act, watch, desktop sense and act, surface run,
  resume swap, job search) records command, outcome and measured
  elapsed time as an institute log event through a bounded
  asynchronous queue: the operation never waits on the database,
  the queue flushes with a declared bound at exit, and overflow
  drops are counted, never silent. Element names and text never
  enter the tunnel. Stations evaluated and kept outside the
  database, with the reason measured before: simulated
  WhatsApp and hot session state. Saved events left browser
  storage for hook definitions in the skeleton.

## Living skeleton

The institute lives in a skeleton, and automation operates
with it, not only inside a panel.

- Root files carry identity and memory: `AGENTS.md`,
  `SOUL.md`, `IDENTITY.md`, `USER.md`, `MEMORY.md`,
  `TOOLS.md`, `HEARTBEAT.md`. Memory writes are governed:
  valid section, deduplicated, secret-like text refused,
  daily log entry in `memory/log/`.
- Saved mission events are hook definitions in
  `hooks/definitions/`, read and merged by the panel and
  saved or deleted on both sides; live event state is in
  `hooks/state/`, the runtime declared in `hooks/runtime/`.
  An event survives closing the panel because its home is
  a file, not browser storage.
- Missions have goal folders in `workspace/goals/` with
  documents, working state, briefs, crons and references.
- `HEARTBEAT.md` declares the periodic checks;
  `workspace/cron.d/` declares schedules by cadence. The
  code remains the owner of each timer; the declaration
  is the map, so nothing runs on a hidden schedule.
- The filesystem watch maps the skeleton to content
  hashes, rescans on its declared cadence and declares
  created, changed and removed files at
  `GET /api/v1/filesystem-watch`. Skeleton state and
  governed actions live at `/api/v1/skeleton`.
- Surfaces, channels, agents and skills are declared in
  `workspace/custom-connectors/`, `channels/`, `agents/`
  and `workspace/custom-skills/`; the code stays in the
  engine, the declaration is the contract.
- Possibilities this opens, each only when built and
  proved: a mission reconfigures memory and the next
  answer already knows; a declared schedule runs a hook
  between conversations and the result lands in the goal
  folder and the daily log; one governed synchronization
  brings the skeleton between copies by hash. None is
  claimed before it runs.

## Cinema review

The virtual operator is supervised in third person. Before a swap
it watches the run as a film from the seat, then floats to the
projection booth and watches the operator watching: the same run,
one level out, where the response can be changed instead of
repeated. The film is reviewed plain and slow, then rewound fast
and replayed forward in color; one quality changes at a time -
speed, distance, color, sound - and a change is kept only when the
next pass proves it better. The brain learns in one pass when the
pass is built right, so the review is built as one clean pass, not
as repetition.

Applied to the institute's own files: one belonging root file per
pass, hash before and after compared and declared, the goal folder
holding what was built so a swap never loses it. During the run the
test asks for alteration of the institute's own documents; at the
declared cycle the machine is told to save what the path built into
`MEMORY.md` through the governed memory path, prove the save by
reading the document back and comparing its hash, and display the
document. Supervision stays outside the film: the owner can pause,
stop or resume at the declared place, and nothing irreversible or
published happens without the owner's word. Leadership governs
the pass: mandate before intelligence, least privilege per file,
separation of approval, execution and audit, named disagreement
instead of averaged judgment, and metrics that change the next
decision.

## Rivals and unknowns

The rival reading is that surface automation is a collection of unrelated tools. The record contradicts it: one element catalog, one five-phase cycle and one sense-act-verify rule govern institute pages, embedded surfaces and native windows alike. Unknowns remain declared where they sit: desktop families beyond UIA, the actionable-element picker and governed skeleton synchronization are future work in ROADMAP.md, not claimed capability here. Owner for each: the owner.


## One-press control, batteries and parts

The traffic light is the whole control, one press per state: green
starts or continues, yellow pauses a run, red latches stop, red again
asks SURE?, red again resets, and after reset the machine is idle -
green live, yellow and red idle. The self-stop procedure runs that
whole sequence alone from one call, confirming each step in order
(pre-stop, latched stop, SURE?, reset, idle confirmed) and declaring
everything normal only when the idle state is verified; the place
held is named in every output, so nothing is lost. Swapping one event
for another, or one belonging file such as SOUL.md or MEMORY.md for
its next version, is the same gesture: one part at a time while the
ring stands, hash or name declared, marker answered before the next
part moves - the tunnel machine changing its own motor pieces.
Below start, pause and stop sit the cartridges: every saved
definition is an animated cartridge, charge measured from the file
itself (ready when it parses, fault when it does not), motion declared
from the control state (playing, charging, breathing, held, latched),
and the seated parts are named with their hashes. A cartridge is a
game when its family is game: ping-pong relays one answered hop at a
time, knowledge-test asks one question per path answered from the
report only. One call seats a game, one call swaps to the next ready
cartridge, and with auto-rotate on the cartridge swaps itself at the
last pass of each path. Remove takes a cartridge out of the panel and
keeps its file for restore; the engine cartridge never removes.
Create writes a new knowledge-test game and seats it. Fusion is a
chamber, not an instant sum: exactly two ready objective cartridges
occupy its capacity of two, one fusion trains at a time, and the
result is collected only when training is ready or the owner speeds
it up. Each cartridge carries measured stats; its breeding order is
its life divided by twenty, capped at 240, and tiers are the order
bands 1-74, 75-149, 150-219 and 220-240. The target order is the
parents' orders added, plus only the increment of a powerup level
the owner chose (levels 1 to 6 cost 1, 2, 4, 8, 15 and 20 and add
1, 2, 4, 8, 15 and 20), capped at 240. Training time is two
thousand seconds per target-order point, declared with start and
ready times; speedup cost is the remaining time in whole hours,
rounded up. Excluded cartridges never fuse, with the reason
declared: fault, the engine itself, chained, worker, listed, or
already training. Fusion is universal, not a cartridge trick: one
engine owns capacity, powerups, order, tier, training and speedup
for every kind that carries measured life - cartridge, game,
definition of any family, belonging part, resident, specialization
station, surface and goal. Two parents of different kinds fuse by
the same chamber and the same declared cost; the result keeps the
family of its own kind, so there is no fusion folder to lose the
origin in. The engine itself, chained, worker, listed, fault and
training parents never fuse, whatever their kind. Definitions load
in declared order, duplicates by name are removed keeping the
first, and load order is part of the machine. The same declared
shape covers the neighbouring mechanics: removed cartridges restore
from their kept file, resources clamp at declared limits instead of
going negative, timers run from persisted timestamps so a restart
resumes the declared place, and research advances in measured steps
with a verdict at the last pass. Evolution keeps the same shape: new
definitions appear as new cartridges, new parts seat by the same
swap, and the three buttons never grow a fourth.

## Training

Training is general, not a family trick. Every definition in every
family is a trainable unit: species says how it works, academy is
its family, level and minLevel gate it, and a rubric declared
before the first cycle says what counts as success. Training values
are not copied constants: they are recalibrated from measured arm
runs, successes, errors, budget breaches, arm milliseconds, budget
milliseconds and measured ring wall time every time the heartbeat
status is read and every time a definition is saved. Experience per
cycle is the rubric count multiplied by the measured success rate
and budget adherence. Build seconds are the measured cycle time
multiplied by the definition's maximum cycles. Experience bands
use cumulative ring counts, with precision from arm time against
budget, robustness from successful runs and chance from errors and
budget breaches. A definition whose actions have no measured runs
declares awaiting metrics and keeps those values empty instead of
borrowing another unit's numbers. Experience is awarded only when
the full rubric passes; a failed or partial cycle gains nothing,
and a definition without a rubric or measured metrics cannot gain
at all. Upgrade is a declared chain to the next definition and
opens only with accumulated experience and a standing verdict,
never automatically. Strategy holds for every unit: map before
descending, respawn by watchdog, loot to the owner, never pull
what is irreversible without the owner, and leave alive over loot.
A level that rises without the rubric hardening is theatre and is
declared failed.

## Geometry shadow

Every definition declares geometry from its real surface actions:
range is the problem classes its organs reach, elevation is the
layers it operates on, minDistance counts the sense and collect
actions before acting, population is its step count, and aggro is
read-only plus declared work. Velocity, interval and bestAgainst
stay empty until measured arm runs exist: velocity is arm
milliseconds over runs, interval is the measured cycle time, and
bestAgainst is the measured success rate per class over the overall
rate. The selector runs in shadow before it may act: hard gates
refuse with a declared reason, then measured score chooses, and the
piston message records chosen, current, divergence and refusals
without changing the seated definition. If shadow never diverges
from the current choice, geometry changes no decision and is
declared failed. External split screens and split rotation are off
by default; they open only when the owner asks to see them.
