# Infrastructure

**Key judgment:** Infrastructure keeps raw values in custody and moves only redacted payloads outward. Decision logic runs server-side; the client sends intent and holds no authority.

## Controls by function

Collection: host and network logs are normalized, timestamped and hashed before correlation. Dispatch: redacted payload to SIEM/SOAR with severity, SLA, state and action; raw values never leave custody. Feeds: external intelligence is scored for reliability and exchanged in structured format.

Deception: canary tokens and honeypot assets are synthetic only; captured sessions are never tested. Analysis: sandbox and reverse engineering run isolated; network forensics records flows and packet capture under custody. Assurance: penetration testing is authorized, scoped and recorded with findings and deadlines.

## Placement and exact-host rule

Application logic runs server-side in Elixir, including interface decisions; app.js is the only client script file and the client sends intent only. Native shell: `lib/a_elite_estrangeira/shell/` holds 15 files, main.rs is a 6-line entry point, and open pub declarations are 0.

BhV Telegram QR navigation is allowed only to the exact host web.telegram.org over HTTPS on port 443; subdomains and lookalike hosts are rejected.

## Update policy

Update policy is notify as an operational state held outside the repository; the former release was deleted, no published release is asserted, and automatic update stays off until the updater fix is proven. The fix — never select a Setup asset, never update when current equals latest — is an open action in ACTION_REGISTER.md.

## Skeleton and private network

Skeleton: identity and memory at the root, declarations in their places, station schemas in `priv/repo/migrations/`, operator in `tools/operator`, provisioning and iso as tools only. The filesystem watch hashes the skeleton and declares change; heartbeat and declared cron state what runs periodically and when.

Private network: workspace and owner machine are members of one closed, identity-bound network; traffic is encrypted, nothing is published publicly, and the operator in `tools/operator` is the working end of the link. Continuity never depends on the link being up.

**Confidence and gaps:** Moderate confidence. Controls are declared in one place, but assurance findings, feed scores and the updater fix have no recorded result here. Gaps: updater proof in the running application; assurance record. Owner: the owner.
