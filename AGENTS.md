# AGENTS.md

Operation manual: durable conventions and lessons.

- Code without comments. Names reflect content in every layer.
- No divergence, no duplication: one official shell, one owner per state.
- Vocabulary grows only with a real production source and a caller.
- Synchronize by content and hash at the destination, never by build result alone.
- Never two builds at once; monitor to done, then test in the reopened application.
- Owner windows are never resized, moved or unmaximized by background work.
- Content enters documents without naming its source.
- Interface in English.
