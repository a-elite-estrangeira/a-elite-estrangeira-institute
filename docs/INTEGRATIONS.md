# Integration Readiness

**Key judgment:** An integration counts as containment only after readiness scoring, and never without reliable confirmation. A declaration is not an integration.

## Scoring

Every integration is scored on: log access, revocation capacity, notification speed, audit rights, SLA, escalation contacts, confirmation semantics, failure and retry handling.

Without reliable confirmation, an integration is never treated as completed containment.

## Named cases

BhV Telegram QR is an exact-host integration: only web.telegram.org over HTTPS on port 443 is allowed. WhatsApp is not treated as an official channel until the official channel is established and recorded.

Declared surfaces live in `workspace/custom-connectors/` with a contract per surface; channels in `channels/`, agents in `agents/`, skills in `workspace/custom-skills/`. A declaration is not an integration: readiness is scored as above before anything counts as containment.

## Private network link

The private network link between the development workspace and the owner machine is a working integration, scored like the others: membership identity, revocation by the owner, encrypted traffic, bearer token from the vault, health refusal without the token. The operator inside the institute is its working end; there is no loose agent. See `docs/devices/tailscale.md`.

**Confidence and gaps:** Low to moderate confidence. The scoring rule is clear, but scoring every integration is an open action in ACTION_REGISTER.md, and the official WhatsApp channel is not yet established. Owner: the owner.
