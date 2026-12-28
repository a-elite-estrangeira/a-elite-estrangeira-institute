# Memory

**Key judgment:** Memory is layered, governed and never silent: curated files are the reading, the database is the record, and every write or divergence leaves a declared trace.

First, the layers. `MEMORY.md` at the root is the curated long-term memory: Facts, Preferences and Commitments. `memory/log/` holds the daily log; every governed memory update leaves a dated entry there. `memory/topics/` holds deep state per subject; `memory/people/` and `memory/groups/` hold one page per person or group, each with its index.

Second, the write path. Writes go through the governed path (`POST /api/v1/skeleton/actions`): valid section only, deduplicated, secret-like text refused, and the daily log entry written in the same move. A memory change without its log entry is not a completed change.

Third, the watch. The skeleton is watched by content hash (`GET /api/v1/filesystem-watch`): a change outside the governed path is declared as a divergence, never absorbed in silence.

The standing tension is curation against record. The database remains the structured record; the memory files are the curated reading of it. The two never diverge without the divergence being declared — the declaration, not the hope of consistency, is the control.

**Confidence and gaps:** High confidence in the layering and write contract as stated. The gap is conformance over time: whether every write in fact took the governed path — owner: the operator, answerable to the hash watch and the daily log.
