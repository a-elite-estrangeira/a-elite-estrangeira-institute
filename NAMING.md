# Naming Convention

**Key judgment:** One canonical name per product in every layer, and a name says what the thing is — divergence is a governance defect, not a style choice.

## Canonical names

The same name, in the same form, wherever the thing appears:

- Product folder: snake_case, identical in live, native, migrations and test.
- Route: kebab-case.
- Module: PascalCase. WhatsApp and AI keep fixed capitalization.
- Table: named by its content, no product prefix.
- Migration file: date-prefixed, YYYYMMDD plus order block per product.
- Commit and document names: English, correct text, no emojis.
- One canonical name per product in every layer; divergence is a governance defect.

## No decorative prefix

A name carries no ornament; identity stays only where it is real.

- Site shell file and module: clean name only, no invented prefix, script `*.js`.
- No decorative prefix: a name says what the thing is. The product name stays only where it is the real identity (application namespace, public title, organization). Internal identifiers, CSS classes, DOM ids, storage keys, JS globals, environment variables and file names carry no product prefix. Renaming a storage key or environment variable migrates the old value once.
- Alert lifecycle: `state` is canonical, `status` is derived from it.

## Document names

Documents are named in lowercase English kebab-case: words joined by hyphens, no capitals, no underscores, the name stating the document's content. This is the declared standard for every document name in the institute.

Renaming existing files and code to this standard is not executed by this declaration. It will come in its own round, with a map of current name to correct name reviewed before anything moves, so links, references and history are carried deliberately rather than broken by a sweep. Until that round runs, a divergent name is recorded as divergent — never silently treated as conforming, and never renamed piecemeal.

## Confidence and gaps

Confidence is high in the standard itself, because each rule above names one form for one layer and leaves no second form standing. The gap is execution: names that diverge today remain divergent until the renaming round runs with its map, and this document declares that round without performing it.
