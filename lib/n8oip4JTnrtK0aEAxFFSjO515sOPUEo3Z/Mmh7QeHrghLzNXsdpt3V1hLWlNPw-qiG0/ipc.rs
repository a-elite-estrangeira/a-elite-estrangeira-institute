use std::sync::Mutex;
use std::time::{Duration, Instant};
use crate::shell::constants::*;

// Exact origin check: scheme + host + port must all match an allowed tuple.
pub(crate) fn ipc_origin_allowed(uri: &str, allowed: &[(&str, &str, Option<u16>)]) -> bool {
    let Some((scheme, rest)) = uri.split_once("://") else {
        return false;
    };
    let authority = rest.split(['/', '?', '#']).next().unwrap_or("");
    if authority.is_empty() || authority.contains('@') {
        return false;
    }
    let (host, port) = match authority.rsplit_once(':') {
        Some((h, p)) => match p.parse::<u16>() {
            Ok(port) => (h, Some(port)),
            Err(_) => return false,
        },
        None => (authority, None),
    };
    let effective_port = port.or(match scheme {
        "https" => Some(443),
        "http" => Some(80),
        _ => None,
    });
    allowed.iter().any(|(s, h, p)| {
        scheme.eq_ignore_ascii_case(s)
            && host.eq_ignore_ascii_case(h)
            && effective_port == *p
    })
}

pub(crate) fn ipc_throttle_ok(last: &Mutex<Instant>, interval: Duration) -> bool {
    let mut guard = last.lock().unwrap_or_else(|e| e.into_inner());
    if guard.elapsed() < interval {
        return false;
    }
    *guard = Instant::now();
    true
}

// Latest-wins coalescing for state IPC (show/hide/placement, overlay
// region): the first message of a burst is sent at once, later ones
// inside the interval replace the single pending slot instead of being
// dropped, and the pending slot flushes when the interval elapses.
// The final state of a burst therefore always arrives while the send
// rate stays bounded by the interval. Each message type owns its own
// coalescer, so one type can never starve another.
pub(crate) struct LatestWins<T> {
    interval: Duration,
    last_sent: Option<Instant>,
    pending: Option<T>,
    scheduled_generation: Option<u64>,
    next_generation: u64,
}

pub(crate) enum Offer<T> {
    SendNow(T),
    // The caller flushes after `flush_in`, passing `generation` back to
    // take_due; a stale generation (cancelled meanwhile) flushes
    // nothing, so queued state never lands on a later page.
    Queued { flush_in: Duration, generation: u64 },
    AlreadyQueued,
}

impl<T> LatestWins<T> {
    pub(crate) fn new(interval: Duration) -> Self {
        Self {
            interval,
            last_sent: None,
            pending: None,
            scheduled_generation: None,
            next_generation: 0,
        }
    }

    pub(crate) fn offer(&mut self, value: T, now: Instant) -> Offer<T> {
        if let Some(last_sent) = self.last_sent {
            let due = last_sent + self.interval;
            if now < due {
                self.pending = Some(value);
                if self.scheduled_generation.is_some() {
                    return Offer::AlreadyQueued;
                }
                self.next_generation += 1;
                let generation = self.next_generation;
                self.scheduled_generation = Some(generation);
                return Offer::Queued {
                    flush_in: due - now,
                    generation,
                };
            }
        }
        // Any pending slot is older than this value; latest wins and
        // its scheduled flush becomes stale.
        self.pending = None;
        self.scheduled_generation = None;
        self.last_sent = Some(now);
        Offer::SendNow(value)
    }

    pub(crate) fn take_due(&mut self, generation: u64, now: Instant) -> Option<T> {
        if self.scheduled_generation != Some(generation) {
            return None;
        }
        if let Some(last_sent) = self.last_sent {
            if now < last_sent + self.interval {
                return None;
            }
        }
        self.scheduled_generation = None;
        let value = self.pending.take()?;
        self.last_sent = Some(now);
        Some(value)
    }

    // Remaining wait for a still-scheduled flush, so an early wakeup
    // re-sleeps instead of losing the pending slot. None when the
    // generation was cancelled or superseded.
    pub(crate) fn flush_wait(&self, generation: u64, now: Instant) -> Option<Duration> {
        if self.scheduled_generation != Some(generation) || self.pending.is_none() {
            return None;
        }
        let due = self.last_sent? + self.interval;
        Some(due.saturating_duration_since(now))
    }

    pub(crate) fn cancel(&mut self) {
        self.pending = None;
        self.scheduled_generation = None;
    }
}

pub(crate) const IPC_LOCAL_ORIGINS: &[(&str, &str, Option<u16>)] = &[
    ("https", "localhost", Some(666)),
    ("https", "127.0.0.1", Some(666)),
];
pub(crate) fn ipc_muse_origin_allowed(uri: &str) -> bool {
    let host = decode(MUSE_HOST);
    let www = decode(MUSE_WWW_HOST);
    ipc_origin_allowed(uri, &[("https", &host, Some(443)), ("https", &www, Some(443))])
}

// telegram_internal payload (the part after "telegram_internal\n"):
// "<visible>\n<x,y,width,height>". There is deliberately no URL field:
// the shell always loads the hardcoded Telegram origin, so a local page
// can only show, hide and place the second slot, never point it
// elsewhere. A bare "<visible>" is accepted so hiding never depends on
// bounds. Anything else, including a URL in the payload, is rejected.
pub(crate) fn parse_telegram_internal(rest: &str) -> Option<(bool, f64, f64, f64, f64)> {
    let mut parts = rest.trim().splitn(2, '\n');
    let visible = match parts.next()?.trim() {
        "true" => true,
        "false" => false,
        _ => return None,
    };
    let Some(bounds) = parts.next() else {
        return Some((visible, 0.0, 0.0, 0.0, 0.0));
    };
    let mut nums = bounds.split(',').map(|v| v.trim().parse::<f64>());
    let (x, y, width, height) = match (nums.next(), nums.next(), nums.next(), nums.next()) {
        (Some(Ok(x)), Some(Ok(y)), Some(Ok(width)), Some(Ok(height))) => (x, y, width, height),
        _ => return None,
    };
    if nums.next().is_some() || ![x, y, width, height].iter().all(|v| v.is_finite()) {
        return None;
    }
    Some((visible, x, y, width, height))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn burst_keeps_the_last_show_hide() {
        let start = Instant::now();
        let interval = Duration::from_millis(20);
        let mut state = LatestWins::new(interval);
        // Show sends at once; hide then show inside the interval queue
        // into one slot, latest wins, nothing is dropped.
        assert!(matches!(state.offer(true, start), Offer::SendNow(true)));
        let generation = match state.offer(false, start + Duration::from_millis(1)) {
            Offer::Queued { flush_in, generation } => {
                assert_eq!(flush_in, Duration::from_millis(19));
                generation
            }
            _ => panic!("second offer must queue"),
        };
        assert!(matches!(
            state.offer(true, start + Duration::from_millis(2)),
            Offer::AlreadyQueued
        ));
        assert_eq!(state.take_due(generation, start + Duration::from_millis(19)), None);
        assert_eq!(
            state.flush_wait(generation, start + Duration::from_millis(19)),
            Some(Duration::from_millis(1))
        );
        assert_eq!(state.take_due(generation, start + interval), Some(true));
        assert_eq!(state.take_due(generation, start + interval), None);
    }

    #[test]
    fn cancel_drops_pending_and_stale_generation_flushes_nothing() {
        let start = Instant::now();
        let interval = Duration::from_millis(20);
        let mut state = LatestWins::new(interval);
        assert!(matches!(state.offer(true, start), Offer::SendNow(true)));
        let stale = match state.offer(true, start + Duration::from_millis(1)) {
            Offer::Queued { generation, .. } => generation,
            _ => panic!("second offer must queue"),
        };
        // Navigation cancels the queued show; a later hide queues under
        // a fresh generation and only that one flushes.
        state.cancel();
        let fresh = match state.offer(false, start + Duration::from_millis(2)) {
            Offer::Queued { generation, .. } => generation,
            _ => panic!("offer after cancel must queue"),
        };
        assert_ne!(stale, fresh);
        assert_eq!(state.take_due(stale, start + interval), None);
        assert_eq!(state.flush_wait(stale, start + interval), None);
        assert_eq!(state.take_due(fresh, start + interval), Some(false));
    }

    #[test]
    fn offer_after_interval_sends_now_and_supersedes_pending() {
        let start = Instant::now();
        let interval = Duration::from_millis(20);
        let mut state = LatestWins::new(interval);
        assert!(matches!(state.offer(true, start), Offer::SendNow(true)));
        let generation = match state.offer(false, start + Duration::from_millis(1)) {
            Offer::Queued { generation, .. } => generation,
            _ => panic!("second offer must queue"),
        };
        assert!(matches!(
            state.offer(true, start + interval),
            Offer::SendNow(true)
        ));
        assert_eq!(state.take_due(generation, start + interval), None);
    }
}
