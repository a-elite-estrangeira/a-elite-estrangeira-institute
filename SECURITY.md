# Security of the Institute

Security at the Institute is human-governed, defensive, and proven with redacted evidence.

## Scope

This policy applies to the Institute code, documents, local runtime, automation, integrations, and security evidence. Security work is defensive: it protects the Institute and the people who rely on it, and it does not authorize access to third-party systems or data.

## Reporting a Vulnerability

Report a suspected vulnerability privately through a private channel already established with the Institute. This document does not create a new reporting address or public channel. Do not publish vulnerability details in a public issue, discussion, pull request, or other public place.

If no private channel has been established, request a private contact without including the vulnerability details, and wait for that channel before sending them.

A useful report contains only what is needed to reproduce and assess the issue:

- The affected component and, when known, the version or commit.
- The conditions required to trigger the issue.
- A minimal reproduction using redacted values.
- The observed impact and the expected secure behavior.
- Redacted evidence, such as hashes, counts, timestamps, and sanitized error names.

Do not access another person's data, disrupt a service, establish persistence, or copy data beyond the minimum needed to confirm the issue. Stop testing if you encounter credentials, personal data, or data that is not yours, and report only that the encounter occurred.

## Redacted Evidence Only

Evidence is redacted only. Never send passwords, tokens, cookies, session data, private keys, recovery codes, personal data, raw logs, or unredacted configuration values. Replace every sensitive value with `[REDACTED]` and provide a hash, count, timestamp, or sanitized description instead.

Screenshots are not required. Do not send a screenshot that contains an account, a credential, a private path, a message, or any other non-public information.

## Response Times

The following are response targets in Brasilia time. The clock starts when a private report with enough redacted information to begin triage is received.

| Severity | Response target |
| --- | --- |
| Critical | 15 minutes |
| High | 1 hour |
| Medium | 4 hours |
| Low | 24 hours |

A confirmed active exposure does not wait for a target time. Containment and revocation begin immediately, and the reporter is updated when it is safe to do so.

## Human Authority

Automation may collect evidence, compare states, draft text, and recommend an action. Automation does not approve its own work and does not authorize access, credential use, disclosure, publication, merging, deletion, or any destructive or irreversible action.

An authorized human makes the final security decision. Approval is specific to the named action and scope; it does not transfer to another action, another scope, or another session.

## Credentials, Access, and Revocation

Access follows least privilege, is limited to a named purpose, and expires when that purpose ends. Credentials are never placed in code, documents, logs, chat, reports, or evidence.

On suspected exposure, revocation comes first: revoke the credential, invalidate active sessions, remove the affected access, and review use before any replacement is issued. A replacement is issued only after an authorized human approves it and the cause of the exposure is understood.

Authorization to test, inspect, or operate may be revoked at any time. Revocation takes effect immediately, the affected work stops, and temporary access created for that work is removed.

## Local Debug Access

Browser debug access through the Chrome DevTools Protocol (CDP) is disabled by default. It is enabled only by explicit human opt-in for a named local session, and it binds to loopback only (`127.0.0.1`). It is never exposed to a local network, a public network, or a forwarding service as part of normal operation.

A debug port is privileged control of the application. It is opened for the shortest necessary time, closed at the end of the session, and verified closed before the work is reported complete.

## Evidence, Verification, and Relock

Before a security-relevant change, record the current state with hashes and counts. After the change, read the result back and verify its hash, line count, structure, and final state. A failed check is reported by name with its cause; a change is not claimed complete on intention, output text, or an unverified copy.

Evidence records the time, actor, scope, action, and result in redacted form. When maintenance or an incident ends, temporary access is revoked, debug access is closed, protected material is relocked, and the relocked state is verified before closure.

## Coordinated Disclosure

Vulnerability details are not disclosed publicly until a fix or mitigation has been verified and an authorized human has approved the timing and content of disclosure. Disclosure contains redacted information only and never exposes credentials, personal data, or a method that would place an unpatched system at risk.

# Detonation Ban

The detonation ban is the permanent local ban enforced only on confirmed
tampering. When tampering is confirmed, the signed ban marker is recorded
against the version 2 hardware fingerprint, the boot gate refuses later
starts with exit code 1 while that marker is present, and ban enforcement
includes self-deletion of the local executable on Windows.

Uncertainty never detonates the ban. An unknown fingerprint, an invalid
marker, or an unproven integrity verdict fails closed with a shutdown and
does not write a new permanent ban marker. A confirmed virtual machine is
refused for that session only and likewise writes no permanent ban marker
and does not delete the local executable.

A false-positive ban has a recovery path: an offline-signed recovery token
with an expiry, bound to the version 2 fingerprint, clears the local
marker. The signing secret is never stored in the repository. The limits of
this protection are named in [Partial](#partial), and the protections that
do not exist yet are named in [Missing](#missing).

## Threats and Not Applied

Threats observed in the Ukraine operations include MBR wipers, DDoS botnets, website defacement, phishing and SMS campaigns, ransomware decoys, data leaks and hacktivist targeting.

The Institute response is detection, shutdown, hardware/account/IP ban, session revocation, redacted evidence, event/ticket creation and authority reporting.

Not applied: wiper, hack-back, debugger termination on third-party machines, computer shutdown of an attacker, or destruction of third-party systems.

Reason: Brazilian law does not authorize private counter-attack. Defense stays inside the Institute, protecting its applications and people without becoming the aggressor.

## Protections

An honest record of the protections that are applied, partially applied, and
still missing. A partial protection is listed as partial, with its limit named.
A missing protection is listed as missing, not as an existing feature.

- [Applied](#applied)
- [Partial](#partial)
- [Missing](#missing)
- [Assets](#assets)
- [Schedules](#schedules)

### Applied

- Periodic anti-debugger and anti-tamper checks run every 2 seconds.
- Eight debugger and integrity triggers are monitored. The eighth trigger,
  an unexpected Image File Execution Options entry, forces a shutdown.
- Seven privileges are dropped.
- Navigation is restricted to local and explicitly allowed hosts.
- Fifteen permissions are denied by default.
- XOR obfuscation is applied where specified in the native code.
- A boot gate exits with code 1 when a local ban marker is present.
- An anti-virtual-machine gate runs at boot on Windows, before the ban
  check. A guest is confirmed only by an exact SMBIOS guest identity,
  by two strong families together (an SMBIOS guest marker and a
  guest-only registry service or key), or by one strong family
  corroborated by a known non-Microsoft hypervisor CPUID vendor. A
  confirmed guest is refused for that session only: the process exits
  with code 1, and no permanent ban marker is written and the local
  executable is not deleted. Raw SMBIOS values are never logged; only
  the signal classes and counts are recorded.
- Ban enforcement includes self-deletion of the local executable on
  Windows.
- The local debugging interface is loopback-only and opt-in, using port
  offsets 0, 1, and 2 from the configured base port.
- The hardware fingerprint is versioned. Version 2 is an HMAC-SHA256 over
  the normalized hardware parts with a domain salt and an environment
  pepper. The legacy unsalted version 1 digest is kept only as a
  dual-check migration path, and a legacy marker is migrated to the
  signed version 2 marker format.
- The ban marker is signed. A tampered or foreign marker is rejected
  instead of being trusted.
- Checks fail closed. An unknown fingerprint, an invalid marker, or an
  unproven integrity verdict forces a shutdown without writing a new
  permanent ban marker, so uncertainty never becomes a permanent ban.
- A false-positive ban has a recovery path. An offline-signed recovery
  token with an expiry, bound to the version 2 fingerprint, clears the
  local marker. The signing secret is never stored in the repository.
- Certificate errors are no longer ignored broadly. The Windows webview
  pins the local certificate by its public key hash instead of using the
  bare ignore-certificate-errors switch, and the live pin was verified
  against the certificate served on the local port.
- The IPC channels verify message origin exactly: scheme, host, and port
  must all match an allowed origin, for the local interface and for the
  embedded browser surfaces.
- The native error page carries a Content Security Policy meta with
  `default-src 'none'`.
- Server-side access control exists. An authenticated admin route can ban
  and unban an IP address, ban and unban an account, revoke one session,
  and revoke every session of an account. Enforcement runs in the browser
  and API pipelines, and the admin pipeline deliberately bypasses
  enforcement so an authenticated operator can always lift a ban.
- Admin authentication fails closed. Without a server environment token
  of at least 32 bytes, the admin routes answer `503 admin_disabled`.
  Token comparison is constant-time.
- Denied access is audited with peppered references only. Raw IP
  addresses, account identifiers, and session identifiers are not used
  as storage keys, audit identifiers, or API responses.

See also [Partial](#partial) for the limits of the items above, and
[Missing](#missing) for the protections that do not exist yet.

### Partial

- **Anti-virtual-machine gate (partial, Windows only, boot only):**
  Outside Windows the verdict is always clean, so there is no
  anti-virtual-machine coverage on other platforms. The gate runs once
  at boot, not in the periodic checks. Weak or host-ambiguous signals
  never block by design: a MAC address prefix alone, a CPUID
  hypervisor vendor alone, a single strong family alone, and the
  Microsoft hypervisor vendor, Hyper-V MAC prefix, and host integration
  services that also appear on a Hyper-V, VBS, or WSL host. A guest
  that hides or renames its SMBIOS identity, guest registry entries,
  and CPUID vendor therefore evades this gate; there is no timing,
  device, or driver enumeration beyond the signals named in
  [Applied](#applied).
- **Hardware ban (partial):** On Windows the fingerprint is derived from
  SMBIOS data, disk identifiers, MAC addresses, and the MachineGUID, and
  the signed marker is stored under HKCU, checked at boot, and enforced
  locally. Enforcement of the permanent hardware ban is still local only:
  the server does not hold a permanent hardware-ban registry, and the
  recovery token must be issued offline and presented through the
  environment. The peppers and the recovery secret come from the
  environment; without a fingerprint pepper, the version 2 fingerprint
  falls back to the deterministic domain salt, which is not a secret.
- **Hardware ban outside Windows (partial, not proven live):** Unix
  fingerprint parts, a marker file, and a Linux tracer check exist in
  code with unit tests, and the code checks on the host. A cross build
  and a runtime run on a real Linux or macOS machine have not been
  proven yet, and Unix never self-deletes. This coverage is therefore
  partial, not applied.
- **Server bans (partial, volatile):** IP bans, account bans, and session
  revocations are temporary entries in an in-memory ETS registry with a
  time to live of at most 24 hours. They do not survive a restart, are
  not shared between nodes, and are not a persistent ban store. Account
  and session checks are inert until a session actually carries an
  account identifier, a session identifier, or a session version; there
  is no account system issuing those values yet. The access pepper comes
  from the environment, with documented fallbacks; a generated pepper
  rotates with the process.
- **Certificate pin (partial, Windows only):** The public key pin applies
  to the Windows webview backend. Other platforms keep the builder
  unchanged and receive no pin arguments. Rotating the local certificate
  requires updating the pinned hash in the native code.
- **Local debugging interface (partial):** The interface is loopback-only and
  opt-in, but it has no authentication token. Any local process that can reach
  the loopback port while the interface is enabled can use it.
- **Content Security Policy (partial):** The Phoenix layer sends a Content
  Security Policy with per-request nonces for scripts and styles, but
  `style-src-attr 'unsafe-inline'` remains. In the native entrypoint, only
  the error page carries a Content Security Policy meta; the main native
  surface relies on the Phoenix policy.
- **Rate limiting (partial):** Rate limiting covers 3 callers. It is not
  general coverage across all callers.
- **Redaction and salting (partial):** Redacted, salted, and peppered
  handling applies in the native layer and in server access control, not
  across every surface.

### Missing

- No persistent or multi-node ban store. Server bans are volatile ETS
  entries and are cleared by a restart.
- No permanent server-side hardware-ban registry, revocation list, or
  unban process. The permanent hardware ban is enforced by the local
  signed marker, with offline recovery only.
- No account system issuing account identifiers or session values, so
  account bans and session revocations have nothing to enforce against
  until such a system exists.
- No proven cross-platform runtime for the Unix fingerprint, marker, and
  tracer checks, and no certificate pin outside the Windows webview.
- No Content Security Policy without `unsafe-inline` in the Phoenix
  layer, and no native Content Security Policy beyond the error page.
- No managed provisioning or rotation for the environment peppers, the
  admin token, or the recovery secret. Each one is supplied through the
  environment by an authorized human.

Until an item in this list is implemented and validated, it stays listed here
as missing. See [Applied](#applied) and [Partial](#partial) for the current
state of the protections that do exist.

### Assets

- Stylesheet assets use long hash filenames with immutable caching, and
  comments are removed from the served files.
- Served assets carry a `?vsn=<hash>` version parameter. A changed hash
  forces an update, so an old cached copy does not hold back a correction.
- Raw hash values are not stable links. The mechanism is the reference:
  the version parameter is computed from the current asset content, and the
  served hash is checked against the on-disk hash after a reload in place.
- Scripts follow one direction: the interface sends intention, and the Elixir
  server decides. Elixir defines the behavior, JavaScript acts as a bridge
  through `push_event` to `window.ipc`, and the native layer owns the
  webview.
- Script assets move from source to minified output to served static files
  with the same `?vsn=<hash>` versioning described above.

### Schedules

- Each protection lot is recorded as a schedule entry when the lot is
  applied, so the state in [Applied](#applied), [Partial](#partial), and
  [Missing](#missing) can be traced back to the change that produced it.
- A schedule entry records the time in Brasilia time, the event, the
  location, the budget, and a note. The note carries the link to the
  corresponding commit.
- Metrics in a schedule entry are recorded in full, without collapsing.
- The schedule entry links to the commit, and the commit links back to the
  relevant anchor in this section: [Applied](#applied),
  [Partial](#partial), [Missing](#missing), or [Assets](#assets).

RON: A Elite Estrangeira Institute
