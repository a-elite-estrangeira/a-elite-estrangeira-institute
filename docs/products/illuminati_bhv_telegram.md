# Illuminati BhV Telegram

`illuminati_bhv_telegram` is a live Telegram surface whose sign-in boundary is exact: QR sign-in only through https://web.telegram.org/ , the exact host, in an isolated profile. Direction lives in the backend; the screen belongs to the surface.

Status: live. Scope: live product surface; QR sign-in only through https://web.telegram.org/ , exact host, isolated profile.

The cycle — direction (known, to discover, readiness check) — is operated through `GET /api/v1/bhv-telegram` and `POST /api/v1/bhv-telegram/actions` (set_direction, check_session). Nothing of that occupies the screen: the embedded surface fills the whole area below the institute header. That split is the design judgment: control is programmatic, presentation is unobstructed.

Authority: the owner approves the map before any change is applied. Naming: see [NAMING.md](../../NAMING.md).
