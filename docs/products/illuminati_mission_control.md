# Illuminati Mission Control

Collaboration sessions and monitor checkpoints.

Purpose: Collaboration sessions and monitor checkpoints.

Scope: live product surface under the same canonical name.
Authority: the owner approves the map before any change is applied.
Naming: see [NAMING.md](../../NAMING.md).
Status: live.
Cycle: direction is declared before collection, collected answers and snapshots are processed, and a closed run disseminates its summary and takes the next question as new direction. The monitor lives in the backend: `GET /api/v1/mission-control` serves the monitor state and `POST /api/v1/mission-control/actions` operates configure, arm, stop and next_question on the open surface. No monitor form occupies the screen; the embedded surface fills the whole area below the institute header.

Mission Control operates with the skeleton: saved events
are hook definitions in `hooks/definitions/`, live state
in `hooks/state/`, missions accumulate in goal folders
under `workspace/goals/`, and governed memory updates
land in `MEMORY.md` with a daily log entry. Heartbeat
and declared cron keep checks running between
conversations; the filesystem watch declares what changed
by content hash. The ten Ask AI modes answer with that
context instead of starting from the conversation alone.
