# Privacy and Credentials

- Secrets live only in environment variables or the secure
  vault, never in the repository, the skeleton or memory.
- Session and cookie-mode grants last seven minutes,
  expire automatically and are never echoed.
- Cookie and session values are never read, copied or
  logged; a signed-in surface is proved by visible markers.
- Administration can lock, pause, revoke and ban; denied
  copy and export attempts are counted.
- Second factor is not yet implemented; it is a known gap
  until the owner decides otherwise.
- The private network link carries operation, never
  custody: no client data, session value or secret crosses
  it, and its bearer lives only in the vault and a local
  file on the owner machine.
