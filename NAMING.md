# Naming Convention

- Product folder: snake_case, identical in live, native, migrations and test.
- Route: kebab-case.
- Module: PascalCase. WhatsApp and AI keep fixed capitalization.
- Table: named by its content, no product prefix.
- Migration file: date-prefixed, YYYYMMDD plus order block per product.
- Commit and document names: English, correct text, no emojis.
- One canonical name per product in every layer; divergence is a governance defect.

- Site shell file and module: clean name only, no invented prefix.
  script `*.js`.
- No decorative prefix: a name says what the thing is. The product
  name stays only where it is the real identity (application
  namespace, public title, organization). Internal identifiers,
  CSS classes, DOM ids, storage keys, JS globals, environment
  variables and file names carry no product prefix. Renaming a
  storage key or environment variable migrates the old value once.
- Alert lifecycle: `state` is canonical, `status` is derived from it.
