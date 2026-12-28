# Playbooks

**Key judgment:** Five cases cover response: single session, mass campaign, privileged account, federated identity and pipeline compromise. Severity, SLA and pre-decided action come from one server definition, so every surface acts on the same decision.

## Single session

Observed, validated, correlated, notified, revocation requested, revoked, swept, eradicated, monitored for recurrence. Owner and SLA from severity.

## Mass campaign

Group by fingerprint and domain, one concerted revocation batch, sibling sweep, recurrence window.

## Privileged account

Immediate pre-authorized revocation, step-up authentication, refresh token invalidation, email first.

## Federated identity

Revoke at the identity provider, confirm by provider response, never by testing the captured session.

## Pipeline compromise

Freeze changes, preserve custody, rotate connectors, independent verification.

## One definition, governed procedures

Severity, SLA, pre-decided action and lifecycle state come from one server definition consumed by the monitoring screen, the dispatch payload and the session alert API. State is the canonical lifecycle value; status is derived from state for external consumers.

Reusable procedures also live as skills in `workspace/custom-skills/` (surface automation, easy apply, detection), each a governed playbook the operator follows; this document remains the response doctrine.

**Confidence and gaps:** High confidence in doctrine as declared. Gap: no exercised result per playbook is recorded here; tabletop execution is an open action in ACTION_REGISTER.md. Owner: the owner.
