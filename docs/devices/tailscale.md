# Tailscale

**Key judgment:** Tailscale is the private link that makes the development workspace and the owner machine one operating surface. It is trusted on narrow terms — private, identity-bound, owner-controlled — and it carries operation, never custody.

## What it is, ranked by decision value

First, the boundary. Each machine joins the private network with its own device identity; membership is granted and revoked by the owner, and a non-member cannot reach the link at all. Traffic between members is encrypted end to end and addressed inside the private network only. Nothing is published to the public internet, and no port is opened on the owner machine's public interface. It is not a public endpoint and not a tunnel to the open internet.

Second, what crosses. The operator inside the institute is the working end of the link: surface actions, file synchronization, and health checks travel over it. There is no separate loose agent to install, copy, or keep alive; the capability lives in the product, in `tools/operator`, declared in the skeleton like every other surface. What crosses is command, result, and measured time, recorded like any other operator action. Client data, session values, and secrets do not travel it.

Third, authentication. Access on the link is bearer-based, held in the secure vault and in a local file on the owner machine. The value never enters the repository, the skeleton, memory, or a log line. A health answer without the token is refused, and that refusal is the proof the boundary holds.

## Governance

Access is a standing decision of the owner, recorded once and reviewed when membership changes. Adding a machine is a change with an owner and a reason; removing one is revocation, effective immediately, with no residual credential left behind.

Continuity does not depend on the link being up. The institute on the owner machine runs, records, and recovers alone; the workspace copy develops and synchronizes when the link returns. A dropped link degrades reach, never integrity: synchronization is proved by content hash at the destination, not by the fact that a transfer reported success.

The standing tension is deliberate and declared: the link is treated as sufficient on its stated terms, and no extra layer is invented on top of a boundary that already proves membership, encryption, and revocation. If the threat model changes, the change is recorded here first, with the decision and its owner, before any mechanism changes.

## Operating rules

- Health before work: the link answers a health check before an operation depends on it, and a refusal or a silence is declared, never retried blind.
- One operation at a time on the owner machine: builds, synchronization, and surface work hold for each other, so the link never carries two competing writers.
- Every crossing is accountable: what was sent, what answered, how long it took. The record lives in the database and the daily log, readable after the fact.
- Screenshots and proof stay on the owner machine; the link carries path and size, not the image.

**Confidence and gaps:** High confidence in the boundary and operating rules as stated, because they are declared as standing decisions with a testable refusal at the health check. The gap is the threat model itself: it is asserted, not enumerated, so a change in what the link must withstand would not be visible here until recorded. Owner: the institute owner, for membership, revocation, and any change to the terms on which the link is trusted.
