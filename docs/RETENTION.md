# Retention and Custody

Retention, custody, legal hold and deletion rules for catalog data and redacted results.

- Raw matrix copies stay outside the repository, in the workspace or encrypted storage.
- The repository holds only names, types, counts, hashes and redacted results.
- Every intake records file hash, batch, parser version and ingestion timestamp.
- Hot retention: alert lifecycle and impact reports.
- Cold retention: catalog, fingerprints and manifests.
- Legal hold suspends deletion until released by the owner.
- Deletion requires owner instruction.

Memory retention: curated memory in `MEMORY.md`, daily
log in `memory/log/`, topics per subject. The database
is the structured record; memory files are its curated
reading. Secret-like text never enters either.
