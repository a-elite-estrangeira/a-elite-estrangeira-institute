# Metrics

**Key judgment:** Metrics read recorded transition timestamps, not estimates, and no speed metric stands without a quality counter metric. Fast and wrong is recorded as wrong, not as fast.

## Equations and counters

- Time to validate = validated_at - detected_at.
- Time to notify = notified_at - detected_at.
- Time to revoke = revoked_at - detected_at.
- Counter metrics: false positives, reopened alerts, recurrence within window.
- Every metric carries equation, timestamps, sample size and window.
- Maturity is a long term goal; short term metrics never stand alone without a quality counter metric.

## Recording

Transition timestamps are recorded per lifecycle step on the detection row, with owner and acknowledgement time, so each equation above reads recorded times instead of estimates.

Update checks record policy state and outcome; a notify outcome is never counted as an installed update.

Skeleton metrics are declared state, not estimates: files watched, divergences, hooks, goals and database schema completeness are read from the backend APIs.

**Confidence and gaps:** High confidence in the definitions. Gap: no current values, sample sizes or windows are recorded in this document, so performance cannot be judged from it. Owner: the owner.
