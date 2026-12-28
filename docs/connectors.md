# Connectors

**Key judgment:** A connector is a contract, not code and not a credential: one folder per surface declares what it is, where its backend lives and what may cross it, while the code stays elsewhere and secrets stay out entirely.

First, the declared set. Surfaces are declared in `workspace/custom-connectors/`, one folder per surface with its `CONNECTOR.md`: BhV Telegram, Career Control, DwB Monitoring, Mission Control and WhatsApp. The declaration states what the surface is, where its backend lives (`/api/v1/...`) and what may cross it. The connector folder is the contract; it does not carry the implementation.

Second, the same pattern repeats by kind. Channels are declared the same way in `channels/`, agents in `agents/`, and reusable procedures as skills in `workspace/custom-skills/`. One declaration discipline governs surfaces, channels, agents and procedures alike.

Third, the hard boundary. No credential lives in a declaration. Secrets stay in the environment or the secure vault; a connector declares the boundary, never the value.

The link between workspace and owner machine is declared in `docs/devices/tailscale.md`: private membership, encrypted traffic, vault-held bearer, operator as the working end.

**Confidence and gaps:** High confidence in the declaration model; it is uniform across kinds and explicit about credentials. The gap this document cannot close is conformance: whether every folder's declaration still matches its backend — owner: the operator, who audits declaration against implementation.
