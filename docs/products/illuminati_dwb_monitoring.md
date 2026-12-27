# Illuminati DwB Monitoring

Dark web monitoring: matrix catalog, detection and alert lifecycle, redacted by design.

Surface: `/illuminati-dwb-monitoring`. Browse drives and folders, scan log files, review Source 1 detection with type, severity, SLA, action, state, owner and acknowledgement, advance the lifecycle, acknowledge alerts, and export results as JSON.

Reports: the scan can generate a basic HTML report and a paginated PDF report (long assessments flow across pages) from the detection table. Reports carry type, severity, counts, SLA, action, state and owner. Source details are withheld by design.

SIEM dispatcher simulation: from the scan, simulate dispatch to the simulated user list. Minimum severity, deduplication, closed-state and acknowledgement rules apply. The preview message never reveals the log source. The same simulation is available through the WhatsApp Leads surface and `POST /api/v1/whatsapp/preview`.

Authority: the owner approves the map before any change is applied.
Naming: see [NAMING.md](../../NAMING.md).
Backend: scan planning, the latest scan state and the simulated dispatch action live in the backend through `GET /api/v1/dwb-monitoring` and `POST /api/v1/dwb-monitoring/actions` (simulate_dispatch). No planning panel occupies the screen; browsing, scanning, reports and export stay on the page because they are the tool itself.

Status: live.
