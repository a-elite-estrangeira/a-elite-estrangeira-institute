# Illuminati WhatsApp Leads

**Key judgment:** WhatsApp Leads is live as simulation only. No real account is connected and no message is sent; its value is proving dispatch rules against simulated users before any real integration is decided.

Status: live as simulation. Real integration requires a separate owner decision, credentials through the secure vault, and explicit approval before any real send.

Surface: `/illuminati-whatsapp-leads` with simulated users, channels, communities, and groups. Automation can be toggled per channel, community, and group. Simulated users can be added in the interface. Users and automation toggles persist in a local state file across reload and restart; contact hashes only, never real numbers.

API: `GET /api/v1/whatsapp` returns the simulation overview (mode, connection, and storage state included). `POST /api/v1/whatsapp/preview` accepts detection rows and returns the simulated dispatch preview. `POST /api/v1/whatsapp/actions` operates add_user, toggle_automation, and simulate from the backend. No information header occupies the screen; users, channels, communities, groups, and the preview stay on the page because they are the tool itself.

The SIEM dispatcher rules are the substance being proved. Detection rows from Illuminati DwB Monitoring are filtered by minimum severity, deduplicated by type, severity, and state, closed states are skipped, acknowledged non-critical alerts are skipped, and deliveries are simulated only for active users. Messages carry type, severity, counts, SLA, action, and state. Source details are withheld by design: no file path, folder, or host identification.

The standing contradiction is declared, not hidden: a leads surface with no real leads and no sends. Read correctly, that is the safeguard — the rules can be exercised end to end while the cost of a wrong rule remains zero.

**Confidence and gaps:** High confidence that the simulation boundary holds, because connection state is exposed in the API overview and real sending is gated behind a separate decision, vault credentials, and explicit approval. The gap is fidelity: simulated users cannot prove delivery, consent, or rate behavior on a real account. Owner: the institute owner, for the real-integration decision and any approval to send.
