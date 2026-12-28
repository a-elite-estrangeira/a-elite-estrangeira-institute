# Goals

**Key judgment:** A mission is a folder with a governed birth: creation validates, refuses secret-like text, builds the full folder ring at once, and logs the event, so the mission's memory survives closing the panel.

First, the home. A mission has its own home under `workspace/goals/<mission>/`:

- `GOAL.md` — objective and status.
- `files/` — documents the mission produces.
- `hidden_files/` — working state not shown as documents.
- `briefs/`, `crons/`, `references/` — briefings, the mission's own declared schedules and its references.

Second, the birth. Creation is governed (`POST /api/v1/skeleton/actions`): title and description are validated, secret-like text is refused, the full folder ring is created at once, and a daily log entry records the birth. Nothing is created piecemeal or unrecorded.

Third, the division of labor. Mission Control operates the mission; the goal folder is where its memory accumulates between runs. Operation is transient, memory is resident — that separation is why a mission survives closing the panel.

**Confidence and gaps:** High confidence in the structure and creation contract as stated. The gap is lifecycle beyond birth: this document does not state how a mission is closed, archived or retired — owner: the owner, to decide the closing rule.
