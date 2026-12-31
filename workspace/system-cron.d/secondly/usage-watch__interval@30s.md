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
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  position: hour
  opposite: completes
  language: clock
  tone: governed
metadata:
  created_by: system
---
Poll the usage watcher. Wake only when a new in/out value crosses the frontier.
