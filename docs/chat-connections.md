# Chat Connections

Declared channels live in `channels/`: Telegram and
WhatsApp. A channel declaration states the surface, its
backend and what may cross it; no credential lives in the
declaration.

With-self surfaces carry the mission parameters in the
message itself: the own echo is recognized and the event
advances without an operator on the other side. See
[chat-connections/whatsapp.md](chat-connections/whatsapp.md).
