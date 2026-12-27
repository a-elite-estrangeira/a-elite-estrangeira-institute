use std::sync::Mutex;
use std::time::{Duration, Instant};
use crate::shell::constants::*;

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

pub(crate) type OutboundAllowlistEntry<'a> = (&'a str, &'a str, u16, &'a str);
pub(crate) const TELEGRAM_OUTBOUND: OutboundAllowlistEntry<'_> =
    ("web.telegram.org", "tcp", 443, "outbound");
pub(crate) const LINKEDIN_OUTBOUND: OutboundAllowlistEntry<'_> =
    ("www.linkedin.com", "tcp", 443, "outbound");

pub(crate) fn outbound_allowlist_entry_allowed(entry: OutboundAllowlistEntry<'_>) -> bool {
    !entry.0.is_empty() && entry.1 == "tcp" && entry.2 == 443 && entry.3 == "outbound"
}

pub(crate) fn ipc_throttle_ok(last: &Mutex<Instant>, interval: Duration) -> bool {
    let mut guard = last.lock().unwrap_or_else(|e| e.into_inner());
    if guard.elapsed() < interval {
        return false;
    }
    *guard = Instant::now();
    true
}

pub(crate) struct LatestWins<T> {
    interval: Duration,
    last_sent: Option<Instant>,
    pending: Option<T>,
    scheduled_generation: Option<u64>,
    next_generation: u64,
}

pub(crate) enum Offer<T> {
    SendNow(T),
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
pub(crate) fn muse_outbound_allowlist() -> [(String, &'static str, u16, &'static str); 2] {
    [
        (decode(MUSE_HOST), "tcp", 443, "outbound"),
        (decode(MUSE_WWW_HOST), "tcp", 443, "outbound"),
    ]
}

pub(crate) fn ipc_muse_origin_allowed(uri: &str) -> bool {
    let entries = muse_outbound_allowlist();
    entries.iter().all(|(host, protocol, port, direction)| {
        outbound_allowlist_entry_allowed((host, protocol, *port, direction))
    }) && ipc_origin_allowed(
        uri,
        &[
            ("https", &entries[0].0, Some(entries[0].2)),
            ("https", &entries[1].0, Some(entries[1].2)),
        ],
    )
}

pub(crate) fn parse_telegram_internal(rest: &str) -> Option<(bool, f64, f64, f64, f64)> {
    parse_child_internal(rest)
}

pub(crate) fn parse_linkedin_internal(rest: &str) -> Option<(bool, f64, f64, f64, f64)> {
    parse_child_internal(rest)
}

fn parse_child_internal(rest: &str) -> Option<(bool, f64, f64, f64, f64)> {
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
