# Build Buy Partner

**Key judgment:** Detection and decision logic are built internally; identity revocation is partnered and hosting and training are bought. Buying a tool does not create the operation, so no purchase substitutes for the internal capability.

## Decisions by capability

| Capability | Decision | Cost basis |
|---|---|---|
| Matrix catalog and taxonomy | build | internal |
| Detection parsers | build | internal |
| Alert lifecycle | build | internal |
| SIEM export | build | internal |
| Identity revocation | partner | provider API |
| Hosting | buy | infrastructure |
| Training | buy | external provision |

## Cost and boundary

Total cost of ownership is reviewed per capability over three years: license, maintenance, administration and exit cost. Server-side Elixir logic and the native shell are built internally; no capability decision moves decision-making to the client.

The rival option — buying detection to save build time — fails on the boundary above: it would move decision logic outside custody. Partnering revocation does not, because confirmation still returns to the institute.

**Confidence and gaps:** Moderate confidence. The decisions and cost basis are recorded, but the three-year review itself is an open action in ACTION_REGISTER.md. Gap owner: the owner.
