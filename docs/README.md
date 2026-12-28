# Operations Index

**Key judgment:** This index is the single entry point for Institute operations, grouping governance, detection and response, operation, the nine product charters and the living skeleton.

Single entry point for the Institute operations. Naming rules live in [NAMING.md](../NAMING.md).

## Governance and charter

- [README.md](README.md) - this index.
- [CHARTER.md](CHARTER.md) - mission, drivers, authority and scope.
- [GOVERNANCE.md](GOVERNANCE.md) - steering, cadence, decisions and document hierarchy.
- [SIZING.md](SIZING.md) - current size, team model and coverage by severity.
- [BUILD_BUY_PARTNER.md](BUILD_BUY_PARTNER.md) - capability decisions and cost basis.
- [PRODUCT_REVIEW.md](PRODUCT_REVIEW.md) - fixed review of the nine products.
- [LEGAL.md](LEGAL.md) - obligations, continuity and preservation.
- [TRAINING.md](TRAINING.md) - tracks by role.

## Detection and response

- [PLAYBOOKS.md](PLAYBOOKS.md) - single session, campaign, privileged, federated and pipeline cases.
- [SOP_CATALOG.md](SOP_CATALOG.md) - procedure catalog with the closed procedures.
- [USE_CASES.md](USE_CASES.md) - what every detection rule carries.
- [CORRELATION.md](CORRELATION.md) - entities, confidence and pivots.
- [HUNTING.md](HUNTING.md) - continuous hunting cadence and leads.
- [RETROHUNT.md](RETROHUNT.md) - reprocessing after new rules.
- [AUTOMATION.md](AUTOMATION.md) - what runs without a human, with pre-authorization, or never.
- [COMMUNICATION.md](COMMUNICATION.md) - severity vocabulary, incident updates and the estimative probability checklist.

## Operation

- [OPERATION.md](OPERATION.md) - case metrics, tabletop, roster and anti-phishing.
- [OPERATING_MODES.md](OPERATING_MODES.md) - normal, surge and freeze.
- [COVERAGE.md](COVERAGE.md) - responder, backup and escalation per severity.
- [METRICS.md](METRICS.md) - metric equations and counter metrics.
- [RETENTION.md](RETENTION.md) - retention, custody and legal hold.
- [INFRASTRUCTURE.md](INFRASTRUCTURE.md) - collection, dispatch, feeds and assurance.
- [INTEGRATIONS.md](INTEGRATIONS.md) - integration readiness scoring.
- [TABLETOP.md](TABLETOP.md) - synthetic exercise from intake to recurrence.
- [ACTION_REGISTER.md](ACTION_REGISTER.md) - open actions with owner and deadline fields.

## Products (9 charters)

- [illuminati_dwb_monitoring](products/illuminati_dwb_monitoring.md)
- [illuminati_writing_engine](products/illuminati_writing_engine.md)
- [illuminati_mission_control](products/illuminati_mission_control.md)
- [illuminati_career_control](products/illuminati_career_control.md)
- [illuminati_invicti_scanner](products/illuminati_invicti_scanner.md)
- [illuminati_invicti_browser](products/illuminati_invicti_browser.md)
- [illuminati_whatsapp_leads](products/illuminati_whatsapp_leads.md)
- [illuminati_lvt_workspace](products/illuminati_lvt_workspace.md) - charter only; not implemented.
- [illuminati_bhv_telegram](products/illuminati_bhv_telegram.md)

## Skeleton

The institute carries a living skeleton: identity and memory
at the root, declared surfaces, channels, agents, skills,
goals, hooks and schedules in their places, all watched by
content hash. The engine (Elixir core, Rust shell) lives
inside it; station schemas live in `priv/repo/migrations/`;
tools are only tools (`tools/operator`, provisioning, iso).

- [memory.md](memory.md) - living memory, governed writes.
- [goals.md](goals.md) - a mission's own home.
- [scheduling-and-watching.md](scheduling-and-watching.md) -
  heartbeat, declared cron, hash watching.
- [connectors.md](connectors.md) - declared surfaces.
- [browser.md](browser.md) - embedded surface doctrine.
- [client-surfaces.md](client-surfaces.md) - live surfaces.
- [chat-connections.md](chat-connections.md) - declared channels.
- [files-and-library.md](files-and-library.md) - file places.
- [data-handling.md](data-handling.md) - record and reading.
- [privacy-and-credentials.md](privacy-and-credentials.md) -
  grants, vault, known gaps.
- Root files: `AGENTS.md` operation manual, `SOUL.md`
  persona, `IDENTITY.md` name and identity, `USER.md` owner,
  `MEMORY.md` curated memory, `TOOLS.md` local notes,
  `HEARTBEAT.md` periodic checks.

**Confidence and gaps:** High confidence in the index as the map of the governed set, because every governed document is linked from its group. Gap: index completeness depends on new documents being added here when created; no automated check is recorded in this document. Owner: the owner.
