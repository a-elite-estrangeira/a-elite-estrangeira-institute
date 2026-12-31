---
id: filesystem-divergence-watch
enabled: true
mode: task
schedule:
  kind: interval
  timezone: America/Sao_Paulo
  every: 1m
delivery: []
synthesizer:
  code: lib/a_elite_estrangeira/personality_synthesizer_clock.ex
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  read: current position, temperament, opposite, opposite temperament, language, opposite language
  tone: temperament of the hour governed by the opposite that completes it before action; time is a named ingredient
metadata:
  created_by: system
---
Poll the filesystem-divergence watcher. Wake only when the set of divergences changes.
