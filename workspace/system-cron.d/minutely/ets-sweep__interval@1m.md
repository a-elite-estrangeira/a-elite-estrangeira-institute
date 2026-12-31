---
id: ets-sweep
enabled: true
mode: task
schedule:
  kind: interval
  every: 1m
  timezone: UTC
synthesizer:
  code: lib/a_elite_estrangeira/personality_synthesizer_clock.ex
  table: docs/PERSONALITY_SYNTHESIZER_CLOCK.md
  read: current position, temperament, opposite, opposite temperament, language, opposite language
  tone: temperament of the hour governed by the opposite that completes it before action; time is a named ingredient
metadata:
  owner: EtsRegistry
---
Run the session registry sweep.
