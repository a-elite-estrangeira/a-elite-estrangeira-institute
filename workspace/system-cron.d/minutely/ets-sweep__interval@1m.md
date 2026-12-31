---
id: ets-sweep
enabled: true
mode: task
schedule:
  kind: interval
  every: 1m
  timezone: UTC
synthesizer:
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  position: hour
  opposite: completes
  language: clock
  tone: governed
metadata:
  owner: EtsRegistry
---
Run the session registry sweep.
