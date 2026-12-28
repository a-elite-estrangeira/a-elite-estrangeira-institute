# Continuous Hunting

**Key judgment:** Hunting is continuous and incremental over what changed since the last checkpoint, not a periodic sweep. Every hunt must end in an owned artifact or it produced only activity.

## Cadence and leads

Cadence: continuous incremental hunts over what entered or changed since the last checkpoint, redacted data only; the schedule is only the safety net. Leads: rare names, rare domains, rare path patterns, new families.

Competing hypotheses are recorded before pivoting. Every hunt ends in a rule, use case, procedure or posture fix with owner and deadline.

## Declaration

Hunt cadence is declared in `workspace/cron.d/` and the heartbeat; change since the last checkpoint is known by content hash where the skeleton is concerned.

**Confidence and gaps:** Moderate confidence. Cadence and outcome rule are declared, but no hunt result is recorded in this document. Gap: a hunt log with artifact, owner and deadline per hunt. Owner: the owner.
