# Continuity and Recovery

- Code lives in three copies: the owner's machine, the
  development workspace and the GitHub repository
  (kaua-silbershlach-parodes/a-elite-estrangeira-institute).
  Baseline commit on main; every change from there is
  measured against it, with lockfiles checked on push.
- Machine restart: rebuild from source within the build
  SLA; tools persist in the workspace.
- Process failure: the supervisor restarts what falls;
  a hung shell is closed and reopened.
- Secret leak: regenerate the secret, reconnect through
  the secure vault, rotate dependent sessions.
- Certificate expiry: generated in memory at boot,
  short validity, nothing to renew by hand.
