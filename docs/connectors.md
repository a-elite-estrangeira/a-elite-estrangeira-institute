# Connectors

Surfaces are declared in `workspace/custom-connectors/`,
one folder per surface with its `CONNECTOR.md`: BhV
Telegram, Career Control, DwB Monitoring, Mission Control
and WhatsApp.

The declaration states what the surface is, where its
backend lives (`/api/v1/...`) and what may cross it. The
code stays in the engine; the connector folder is the
contract. Channels are declared the same way in
`channels/`, agents in `agents/`, and reusable procedures
as skills in `workspace/custom-skills/`.

No credential lives in a declaration. Secrets stay in the
environment or the secure vault; a connector declares the
boundary, never the value.

The link between workspace and owner machine is declared in
`docs/devices/tailscale.md`: private membership, encrypted
traffic, vault-held bearer, operator as the working end.
