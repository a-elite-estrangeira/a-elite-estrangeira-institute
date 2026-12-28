# Retention and Custody

**Key judgment:** The repository holds names, types, counts, hashes and redacted results — never raw matrix copies. Legal hold suspends deletion, and deletion itself requires owner instruction.

## Custody rules

- Raw matrix copies stay outside the repository, in the workspace or encrypted storage.
- The repository holds only names, types, counts, hashes and redacted results.
- Every intake records file hash, batch, parser version and ingestion timestamp.
- Hot retention: alert lifecycle and impact reports.
- Cold retention: catalog, fingerprints and manifests.
- Legal hold suspends deletion until released by the owner.
- Deletion requires owner instruction.

## Memory retention

Memory retention: curated memory in `MEMORY.md`, daily log in `memory/log/`, topics per subject. The database is the structured record; memory files are its curated reading. Secret-like text never enters either.

**Confidence and gaps:** High confidence in the custody rules as declared. Gap: hot and cold retention periods are named by class, not by duration. Owner: the owner.
