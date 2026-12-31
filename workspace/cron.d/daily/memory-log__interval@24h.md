---
id: memory-log
enabled: false
mode: task
schedule:
  kind: interval
  every: 24h
  timezone: America/Sao_Paulo
synthesizer:
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  position: hour
  opposite: completes
  language: clock
  tone: governed
metadata:
  owner: SkeletonStore
---
Write the daily curated reading of the institute log into memory/log. The database remains the record; the file is the reading.
