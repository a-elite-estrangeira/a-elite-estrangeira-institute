# Illuminati Career Control

Own-account career control across professional platforms.

Purpose: Own-account career control across professional platforms: resume versions with swappable PDF, automated applications, and full profile management of certifications and courses.

Scope: persistent own-account surface at /illuminati-career-control. Browser profile import detects Brave profiles by metadata only and imports only the profile named Personal in this round. Import is an opaque copy inside the owner's machine to `browser-data/imported/brave-personal`, caches excluded, previous import backed up, original profile untouched, and only import metadata recorded. No credential value is read, copied out, exported, logged or stored by the institute.
Authority: the owner approves the map before any change is applied.
Naming: see [NAMING.md](../../NAMING.md).
Status: Brave Personal import with visible session health; collection and sending are not live.
Cycle: a visible direction bar above the surface declares what is known and what is to be discovered before the surface is collected.
Session route: encrypted browser session state is bound to the original browser profile and does not become a signed-in session when the profile folder is copied to another user-data directory. The imported copy carries profile data; Career Control embeds the original Brave Personal profile surface as a child window inside the institute window, positioned in the Career Control surface area, so the existing signed-in session persists without a new sign-in and without an external browser window as the destination. A copied profile in the internal WebView2 surface lands on a sign-in page and is declared expired, never treated as active; that route is not used for the session.
Session health: visible window titles and surface markers only classify the session as active, expired or unknown, with the last checked time shown on the page. A login, checkpoint or 2FA surface is declared expired and waits for manual owner sign-in. It never automates credentials, bypasses a checkpoint or performs bulk actions. The original profile keeps its own user agent and locale between sessions so the profile identity does not churn.
Removal: removing the import deletes only the imported copy after confirmation. Reimport backs up the previous imported copy first. Imported profile data stays under `browser-data/`, which is ignored by git.
