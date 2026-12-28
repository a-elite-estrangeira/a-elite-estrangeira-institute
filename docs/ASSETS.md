# Asset Inventory

- Source: lib, test, config, tools, docs, schedules,
  and the skeleton (root memory files, memory/, hooks/,
  workspace/, agents/, channels/, subscriptions/, user/).
- Station schemas: priv/repo/migrations, one per station.
- Public: priv/static, README, docs, schedules.
- Internal: source, tests, logs, session state, alerts.
- Secret: keys, salts, tokens, private keys, browser
  profiles. Environment or vault only.
- Copies: owner's machine, development workspace and
  GitHub repository. Three copies, one baseline.
