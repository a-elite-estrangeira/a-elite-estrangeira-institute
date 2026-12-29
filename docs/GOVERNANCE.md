# Governance

The owner chairs governance and approves mandatory levels; seats, cadence and risk appetite are declared, but unfilled seats claim no function. A placeholder declares its place until the function runs.

Moderate confidence. Structure and hierarchy are declared, but the product, legal, operations and technology seats are not yet named as filled; that is an open action in ACTION_REGISTER.md. Owner: the owner.

## Steering and cadence

Steering: the owner chairs; product, legal, operations and technology seats are named as they are filled. Cadence: fixed review of the nine product charters, with maturity, metrics and SLO state.

Decisions are recorded with owner and deadline; exceptions carry justification and expiry. Risk appetite: exposed session is contained in minutes; acceptable interruption is defined per product in its charter.

## Administration roles

The installer of an institute is deterministically its Owner Admin; no election, no claim. Below that seat, approval, execution and audit are separate roles, each with the least privilege its mandate needs: Operator executes approved missions and never approves its own work; Analyst reads, judges and recommends and never executes; Auditor is read-only over logs, counts and hashes. Client is an authenticated account with its own panel and no administration or audit mandate. Exterior is outside the installation and sees only declared public content and the entrances to sign in, sign up and the Client panel; protected sections and role mandates are not sent to it. The avatar menu declares Admin, Exterior and Client below Sign in and Sign up, or below Sign out for an active account, and `GET /api/v1/admin-roles` declares the current role, the three panels and, only for an authorized administrator, every mandate.

The Admin panel gathers the existing administration contents: the five surfaces, access control and its security counts, database state, filesystem watch, skeleton state and recovery-code issuance. The Exterior panel gathers the existing public contents: the institute statement, courses, the intelligence cycle and account entrances. The Client panel gathers the account entrance or active session, the five surfaces, seven-minute grants, lock and pause, and the copy and export gate; later client pages attach there without claiming a function before they run.

Account pages live inside the one official shell, like every other page: header, footer and Ask AI stay, and only the main content changes. The restored account content keeps its own isolated styling inside that main area, so it cannot restyle the house around it, and the house cannot restyle it. Sign-in and sign-up open from the avatar menu and from their direct addresses in the same place, directly on the account screen itself with no intermediate page before it; returning restores the previous main content with its original nodes. One shell, one owner per state, no second house inside the first.

Accounts are local to the installation. Passwords are stored only as salted hashes; personal name, gender and birth date are not stored, and birth date is checked only as a valid date because no age threshold was recovered with the account pages. A child profile requires an authenticated guardian and declared consent, and does not store the child's birth date. Recovery codes are issued only from the installation itself, expire, work once and revoke existing sessions when used.

## Machine boundary

The mission heartbeat moves on its own inside the installation, one read-only piston per beat, and its allowed boundary is permanent: it senses and reports, and anything irreversible stays with the owner. Its first long run was called by the owner at ring 25, cycle 146, closed ring 26 at cycle 162 with zero consecutive arm errors, and stood ready at ring 27 when the owner closed the application by hand. The machine continuing while a milestone was prepared and published is governance in operation, not an exception to it: publication is an event over the house, never the house stopping to be published, and closing the application pauses the machine by its written state rather than by losing its place.

## Document hierarchy

Document hierarchy: charter, policy, standard, guideline, procedure. Mandatory levels require owner approval.

The nine-product roster is recorded in CHARTER.md; a charter is complete only when its own document is finished and approved.

Document hierarchy in the skeleton: root identity and memory files, this policy set in `docs/`, declarations per surface, channel, agent and skill, and the daily log as the dated record. A placeholder declares its place; it claims no function until the function runs.
