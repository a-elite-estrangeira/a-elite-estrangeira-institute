# Illuminati BhV Telegram

Live Telegram surface with QR sign-in through the exact official host in an isolated profile.

Purpose: BhV Telegram surface with QR sign-in only through https://web.telegram.org/ , the exact host, in an isolated profile.

Scope: live product surface; QR sign-in only through https://web.telegram.org/ , exact host, isolated profile.
Authority: the owner approves the map before any change is applied.
Naming: see [NAMING.md](../../NAMING.md).
Status: live.
Cycle: direction (known, to discover, readiness check) lives in the backend and is operated through `GET /api/v1/bhv-telegram` and `POST /api/v1/bhv-telegram/actions` (set_direction, check_session). Nothing of that occupies the screen: the embedded surface fills the whole area below the institute header.
