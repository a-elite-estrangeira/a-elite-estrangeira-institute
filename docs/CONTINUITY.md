# Continuity and Recovery

**Key judgment:** Continuity rests on three copies of the code and on declared recovery paths per failure type. No single machine, process or secret is a single point of loss.

## Copies and baseline

Code lives in three copies: the owner's machine, the development workspace and the GitHub repository. The baseline commit is on main; every change from there is measured against it, with lockfiles checked on push.

## Failure paths

Machine restart: rebuild from source within the build SLA; tools persist in the workspace. Process failure: the supervisor restarts what falls; a hung shell is closed and reopened.

Skeleton continuity: memory, hook definitions, goal folders and declared schedules are files in the three copies, watched by content hash; a divergence between copies is declared by hash, never absorbed in silence. A live mission event resumes from `hooks/state/` after reload or restart.

Secret leak: regenerate the secret, reconnect through the secure vault, rotate dependent sessions. Certificate expiry: generated in memory at boot, short validity, nothing to renew by hand.

**Confidence and gaps:** Moderate confidence. The paths are declared and the copies exist, but recovery is not recorded here as exercised end to end. Gap: a timed restore test with its result. Owner: the owner.
