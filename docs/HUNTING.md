# Continuous Hunting

Scheduled hunts over the catalog and registry, ending in owned outcomes.

Cadence: continuous incremental hunts over what entered or changed since the last checkpoint, redacted data only; the schedule is only the safety net.
Leads: rare names, rare domains, rare path patterns, new families.
Competing hypotheses are recorded before pivoting.
Every hunt ends in a rule, use case, procedure or posture fix with owner and deadline.

Hunt cadence is declared in `workspace/cron.d/` and the
heartbeat; change since the last checkpoint is known by
content hash where the skeleton is concerned.
