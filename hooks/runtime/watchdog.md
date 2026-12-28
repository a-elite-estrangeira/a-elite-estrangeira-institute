# Watchdog

Mission watchdog: no response in 90 seconds resends the same step, up to 5 retries. Live state persists in hooks/state and restores the same step after reload or restart. Saved events live in hooks/definitions; browser storage is only a cache.
