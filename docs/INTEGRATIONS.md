# Integration Readiness

Readiness scoring for every integration before it counts as containment.

Every integration is scored on: log access, revocation capacity, notification speed, audit rights, SLA, escalation contacts, confirmation semantics, failure and retry handling.

Without reliable confirmation, an integration is never treated as completed containment.

BhV Telegram QR is an exact-host integration: only web.telegram.org over HTTPS on port 443 is allowed.
WhatsApp is not treated as an official channel until the official channel is established and recorded.

Declared surfaces live in `workspace/custom-connectors/`
with a contract per surface; channels in `channels/`,
agents in `agents/`, skills in `workspace/custom-skills/`.
A declaration is not an integration: readiness is scored
as above before anything counts as containment.
