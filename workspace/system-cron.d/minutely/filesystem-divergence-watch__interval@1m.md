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
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  position: hour
  opposite: completes
  language: clock
  tone: governed
metadata:
  created_by: system
---
Poll the filesystem-divergence watcher. Wake only when the set of divergences changes.
