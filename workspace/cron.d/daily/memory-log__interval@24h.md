---
id: memory-log
enabled: false
mode: task
schedule:
  kind: interval
  every: 24h
  timezone: America/Sao_Paulo
synthesizer:
  code: lib/a_elite_estrangeira/personality_synthesizer_clock.ex
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  read: current position, temperament, opposite, opposite temperament, language, opposite language
  tone: temperament of the hour governed by the opposite that completes it before action; time is a named ingredient
metadata:
  owner: SkeletonStore
---
Write the daily curated reading of the institute log into memory/log. The database remains the record; the file is the reading.
