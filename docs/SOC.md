# Security Operations

**Key judgment:** Security operations detect, triage and respond before events become incidents, with handling start times set by priority. Analysis states probability on the declared scale and considers alternatives before concluding.

## Mission

Detect, triage, and respond to security events in the institute before they become incidents.

## Scope

- Collection: Alerts, DwB monitoring, session alerts.
- Detection: spike, slow burn, and flatline windows with named thresholds.
- Response: ban, revoke, and rate limit through the admin API.
- Escalation: SIEM dispatch with validated destination.

## Service levels

- Routine handling starts within 24 hours.
- High priority handling starts within 4 hours.

## Analysis

Honor doubt. Consider alternatives. State probability with the scale in docs/COMMUNICATION.md.

**Confidence and gaps:** Moderate confidence. Scope and service levels are declared, but detection thresholds are named as existing without values recorded here. Gap: threshold values per window. Owner: the owner.
