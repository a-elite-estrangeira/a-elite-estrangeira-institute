# Asset Inventory

**Key judgment:** Assets separate into public, internal and secret classes, and the separation decides handling. Secret material never enters the repository copies that carry everything else.

## Inventory by class

Source assets are `lib`, `test`, `config`, `tools`, `docs`, `schedules`, and the skeleton: root memory files, `memory/`, `hooks/`, `workspace/`, `agents/`, `channels/`, `subscriptions/` and `user/`. Station schemas live in `priv/repo/migrations`, one per station.

Public assets are `priv/static`, README, docs and schedules. Internal assets are source, tests, logs, session state and alerts. Secret assets are keys, salts, tokens, private keys and browser profiles; they live in environment or vault only.

## Copies

Three copies exist: the owner's machine, the development workspace and the GitHub repository. Three copies, one baseline. Divergence between copies is a defect to declare, not a variant to keep.

**Confidence and gaps:** High confidence in the classification, because it matches the repository layout. Gaps: no per-asset owner or review date is recorded here. Owner: the owner.
