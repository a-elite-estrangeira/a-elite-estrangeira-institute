# Illuminati Mission Control

**Key judgment:** Mission Control is the live collaboration surface where direction is declared before collection and a closed run disseminates its summary into the next question. The monitor lives in the backend; the screen belongs to the embedded surface.

Status: live. Scope: live product surface under the same canonical name. Purpose: collaboration sessions and monitor checkpoints.

The cycle is the operating judgment: direction is declared before collection, collected answers and snapshots are processed, and a closed run disseminates its summary and takes the next question as new direction. The monitor is operated through `GET /api/v1/mission-control`, which serves the monitor state, and `POST /api/v1/mission-control/actions`, which operates configure, arm, stop, and next_question on the open surface. No monitor form occupies the screen; the embedded surface fills the whole area below the institute header.

Mission Control operates with the skeleton: saved events are hook definitions in `hooks/definitions/`, live state in `hooks/state/`, missions accumulate in goal folders under `workspace/goals/`, and governed memory updates land in `MEMORY.md` with a daily log entry. Heartbeat and declared cron keep checks running between conversations; the filesystem watch declares what changed by content hash. The ten Ask AI modes answer with that context instead of starting from the conversation alone.

Authority: the owner approves the map before any change is applied. Naming: see [NAMING.md](../../NAMING.md).

**Confidence and gaps:** High confidence in the live status, the cycle order, and where state lives, all stated as present structure. The gap is failure behavior: what a stalled, aborted, or partially collected run declares, and how recovery is proved, is not described here. Owner: the institute owner, for map approval and for the direction each run declares.
