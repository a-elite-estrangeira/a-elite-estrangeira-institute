# Illuminati DwB Monitoring

**Key judgment:** DwB Monitoring is live dark web monitoring built around redaction: detections are reviewed, advanced, and reported with type, severity, SLA, action, state, and owner — while source details are withheld by design.

Status: live. Surface: `/illuminati-dwb-monitoring`. Browse drives and folders, scan log files, review Source 1 detection with type, severity, SLA, action, state, owner, and acknowledgement, advance the lifecycle, acknowledge alerts, and export results as JSON.

Reports follow the same rule. The scan can generate a basic HTML report and a paginated PDF report (long assessments flow across pages) from the detection table. Reports carry type, severity, counts, SLA, action, state, and owner. Source details are withheld by design.

The SIEM dispatcher is simulation, and the distinction matters. From the scan, simulate dispatch to the simulated user list; minimum severity, deduplication, closed-state, and acknowledgement rules apply, and the preview message never reveals the log source. The same simulation is available through the WhatsApp Leads surface and `POST /api/v1/whatsapp/preview`. Nothing here claims a real dispatch.

Backend: scan planning, the latest scan state, and the simulated dispatch action live in the backend through `GET /api/v1/dwb-monitoring` and `POST /api/v1/dwb-monitoring/actions` (simulate_dispatch). No planning panel occupies the screen; browsing, scanning, reports, and export stay on the page because they are the tool itself.

Authority: the owner approves the map before any change is applied. Naming: see [NAMING.md](../../NAMING.md).

**Confidence and gaps:** High confidence in the live surface, report outputs, and redaction rule, all stated as present behavior. The gap is detection quality: coverage, false-positive behavior, and what Source 1 does not see are not assessed here, so live must not be read as complete. Owner: the institute owner, for map approval and any move from simulated to real dispatch.
