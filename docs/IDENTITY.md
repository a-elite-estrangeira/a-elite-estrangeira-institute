# Identity and Access

- Least privilege: browser, API, and admin pipelines
  are separate; admin routes require admin auth.
- Secrets live only in environment variables or the
  secure vault, never in the repository.
- Access can be banned and sessions revoked through
  the admin API.
- Second factor is not yet implemented; it is a known
  gap until the owner decides otherwise.

- Access grants and the session last seven minutes and
  expire automatically; administration can lock the
  client screen, pause in real time, revoke and ban.
- Identity files at the root (`IDENTITY.md`, `USER.md`,
  `SOUL.md`) declare who the institute and the owner are;
  they carry no credential.
