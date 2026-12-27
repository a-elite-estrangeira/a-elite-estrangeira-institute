# Identity and Access

- Least privilege: browser, API, and admin pipelines
  are separate; admin routes require admin auth.
- Secrets live only in environment variables or the
  secure vault, never in the repository.
- Access can be banned and sessions revoked through
  the admin API.
- Second factor is not yet implemented; it is a known
  gap until the owner decides otherwise.
