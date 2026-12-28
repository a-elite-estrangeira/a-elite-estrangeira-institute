# Correlation Model

**Key judgment:** Correlation runs on hashed, redacted metadata only, server-side. Raw values never enter a pivot, so analysis cannot become a second copy of the exposure.

## Entities and relations

Entities: matrix, source fingerprint, artifact, parser observation, domain, account hash, session hash, customer, incident, revocation action.

Every relation carries confidence, origin, parser and taxonomy version, and timestamp. A relation without that provenance is not evidence.

## Pivots and placement

Pivots run by account, domain, source, matrix or infrastructure, always on hash and redacted metadata, never raw values. Correlation decisions run server-side in Elixir; the client sends intent only.

**Confidence and gaps:** High confidence in the model as declared. Gap: confidence scoring for a relation is named but its scale is not defined in this document. Owner: the owner.
