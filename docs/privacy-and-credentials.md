# Privacy and Credentials

**Key judgment:** Secrets live only in environment variables or the secure vault, sessions expire in seven minutes and are never echoed, and the one declared weakness is the absence of a second factor.

First, custody. Secrets live only in environment variables or the secure vault, never in the repository, the skeleton or memory. Cookie and session values are never read, copied or logged; a signed-in surface is proved by visible markers, not by inspecting the value that grants access.

Second, expiry and enforcement. Session and cookie-mode grants last seven minutes, expire automatically and are never echoed. Administration can lock, pause, revoke and ban; denied copy and export attempts are counted.

Third, the transport boundary. The private network link carries operation, never custody: no client data, session value or secret crosses it, and its bearer is held only in the vault and a local file on the owner machine.

The contradiction is declared, not hidden: a system this strict about custody has no second factor. Second factor is not yet implemented; it is a known gap until the owner decides otherwise.

**Confidence and gaps:** High confidence in the custody, expiry and enforcement rules as stated, and in the honesty of the declared gap. The gap is the second factor itself — owner: the owner, whose decision activates or permanently waives it.
