# TOOLS.md

Local tool notes.

- Operator: tools/operator, deterministic surface catalog.
- Database schemas: priv/repo/migrations, organized by station.
- Provisioning: tools/provisioning, idempotent.
- Image preparation: tools/iso.
- Skeleton watch: config/filesystem_watch_hashes.json, content hash map.

- Cinema review: seat, booth, rewind. One belonging file per pass,
  hash compared before and after, result saved to the goal folder
  and, at the declared cycle, to MEMORY.md by the governed path.

## Cinema review passes
- Cinema pass 1 (seat): watch this file operate as written, from the seat, before changing it.
- Cinema pass 2 (booth): watch the operator watch this file, in third person, and name one quality to change.
- Cinema pass 3 (color): rewind fast, act forward in color, keep the change only when the next cycle proves it.
- Cinema pass 4 (chat): this swap was proved in the supervision chat, one file at a time, marker answered before the next file moved.
