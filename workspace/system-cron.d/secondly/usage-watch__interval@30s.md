---
id: usage-watch
enabled: true
mode: task
schedule:
  kind: interval
  timezone: America/Sao_Paulo
  every: 30s
delivery: []
synthesizer:
  code: lib/a_elite_estrangeira/personality_synthesizer_clock.ex
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  read: current position, temperament, opposite, opposite temperament, language, opposite language
  tone: temperament of the hour governed by the opposite that completes it before action; time is a named ingredient
metadata:
  created_by: system
---
Poll the usage watcher. Wake only when a new in/out value crosses the frontier.
