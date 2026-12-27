# Correlation Model

Entities, relations and pivots over hashed, redacted metadata.

Entities: matrix, source fingerprint, artifact, parser observation, domain, account hash, session hash, customer, incident, revocation action.

Every relation carries confidence, origin, parser and taxonomy version, and timestamp.

Pivots run by account, domain, source, matrix or infrastructure, always on hash and redacted metadata, never raw values.

Correlation decisions run server-side in Elixir; the client sends intent only.
