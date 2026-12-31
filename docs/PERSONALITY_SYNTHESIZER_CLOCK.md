# Personality Synthesizer Clock

The clock governs. The cron is the clock, the personality
synthesizer is the dial. Time is not altered; time is ridden.
Each hour falls on one position of the dial, and the opposite
position completes it before action. Time is a named
ingredient in every piston message, beside desire, image,
direction and balance.

## The dial

| Position | Temperament | Opposite |
|---|---|---|
| 12 | dominant, aggressive, impulsive, authoritarian, pioneer | 6 |
| 1 | dominant by nature, didactic, questioning mind | 7 |
| 2 | more mental, social affability decreasing | 8 |
| 3 | intellectual, arrogant, cynical, mystical and abstract | 9 |
| 4 | genius, pure intellectual, thinker over doer, introspective | 10 |
| 5 | practical, constant, dependent, flexible, good at office work | 11 |
| 6 | consistent, devoted, dedicated, receptive, generous, faithful | 12 |
| 7 | keeps the qualities of six, with more social inclination | 1 |
| 8 | does more than thinks, pleasant, sociable, humor when talk turns serious | 2 |
| 9 | emotional, gregarious, earthy, sociable, humor in serious debate | 3 |
| 10 | assertive, need to dominate, affability sacrificed | 4 |
| 11 | authoritarian stereotype, exceeded only by twelve | 5 |

Hour mapping: hour 0 or 12 is position 12, 13 is 1, 14 is 2,
and so on, hour modulo 12 with 0 becoming 12. Local time is
America/Sao_Paulo, declared when the zone is unavailable.

## How it governs

The heartbeat state exposes the current position, temperament,
opposite and opposite temperament. Every piston message
carries the clock line, so the declared tone changes with the
hour while the work itself stays governed: green continues,
yellow pauses, red latches stop. The opposite completes the
temperament of the hour before action; the same word at the
complementary hour holds, at the equal hour it bores.

All twelve positions were tested in the running application
on 2026-12-30, each changing temperament, opposite and
opposite temperament in state, with supervised pistons under
positions 12, 6, 10 and 4 proving the pairs invert in the
piston line.
