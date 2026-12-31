---
id: alerts-log-volume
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
  owner: Alerts
---
Run the log volume check.
