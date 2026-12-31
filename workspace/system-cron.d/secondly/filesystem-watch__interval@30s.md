---
id: filesystem-watch
enabled: true
mode: task
schedule:
  kind: interval
  every: 30s
  timezone: UTC
synthesizer:
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  position: hour
  opposite: completes
  language: clock
  tone: governed
metadata:
  owner: FilesystemWatch
---
Run the skeleton hash scan.
