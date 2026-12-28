use std::io::Write;
use std::sync::atomic::{AtomicU64, Ordering};
use std::sync::mpsc::{sync_channel, Receiver, SyncSender, TrySendError};
use std::sync::{Arc, OnceLock};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
#[cfg(windows)]
use crate::shell::security::random_128_hex;

pub(crate) fn unix_now() -> Duration {
    SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .unwrap_or(Duration::ZERO)
}

pub(crate) fn request_id() -> String {
    #[cfg(windows)]
    {
        if let Some(random) = random_128_hex() {
            return random;
        }
    }
    format!("{:x}", unix_now().as_nanos())
}

pub(crate) fn js_escape(text: &str) -> String {
    let mut out = String::with_capacity(text.len());
    for ch in text.chars() {
        match ch {
            '\\' => out.push_str("\\\\"),
            '"' => out.push_str("\\\""),
            '\n' => out.push_str("\\n"),
            '\r' => out.push_str("\\r"),
            '\t' => out.push_str("\\t"),
            c if (c as u32) < 0x20 => out.push_str(&format!("\\u{:04x}", c as u32)),
            c => out.push(c),
        }
    }
    out
}

const LOG_QUEUE_CAPACITY: usize = 1024;
const LOG_BATCH_LIMIT: usize = 256;

enum LogMessage {
    Line(String),
    Flush(SyncSender<()>),
}

struct LogQueue {
    sender: SyncSender<LogMessage>,
    dropped: Arc<AtomicU64>,
}

impl LogQueue {
    fn offer(&self, line: String) -> bool {
        match self.sender.try_send(LogMessage::Line(line)) {
            Ok(()) => true,
            Err(TrySendError::Full(_)) | Err(TrySendError::Disconnected(_)) => {
                self.dropped.fetch_add(1, Ordering::Relaxed);
                false
            }
        }
    }

    fn flush(&self, timeout: Duration) -> bool {
        let deadline = Instant::now() + timeout;
        let (ack_sender, ack_receiver) = sync_channel::<()>(0);
        loop {
            match self.sender.try_send(LogMessage::Flush(ack_sender.clone())) {
                Ok(()) => break,
                Err(TrySendError::Full(_)) if Instant::now() < deadline => {
                    std::thread::sleep(Duration::from_millis(1));
                }
                Err(_) => return false,
            }
        }
        ack_receiver
            .recv_timeout(deadline.saturating_duration_since(Instant::now()))
            .is_ok()
    }
}

fn dropped_line(dropped: u64) -> String {
    format!(
        "{{\"timestamp\":{},\"level\":\"warning\",\"source\":\"shell\",\"event\":\"log_dropped count={}\",\"request_id\":\"\"}}",
        unix_now().as_millis(),
        dropped
    )
}

fn write_log_batch<W: Write>(
    writer: &mut W,
    receiver: &Receiver<LogMessage>,
    first: LogMessage,
    dropped: &AtomicU64,
) {
    let mut pending = Some(first);
    let mut written = 0usize;
    while let Some(message) = pending.take() {
        match message {
            LogMessage::Line(line) => {
                let _ = writeln!(writer, "{line}");
                written += 1;
            }
            LogMessage::Flush(ack) => {
                let count = dropped.swap(0, Ordering::Relaxed);
                if count > 0 {
                    let _ = writeln!(writer, "{}", dropped_line(count));
                }
                let _ = writer.flush();
                let _ = ack.send(());
                return;
            }
        }
        if written >= LOG_BATCH_LIMIT {
            break;
        }
        pending = receiver.try_recv().ok();
    }
    let count = dropped.swap(0, Ordering::Relaxed);
    if count > 0 {
        let _ = writeln!(writer, "{}", dropped_line(count));
    }
    let _ = writer.flush();
}

fn log_queue() -> Option<&'static LogQueue> {
    static QUEUE: OnceLock<Option<LogQueue>> = OnceLock::new();
    QUEUE
        .get_or_init(|| {
            let (sender, receiver) = sync_channel::<LogMessage>(LOG_QUEUE_CAPACITY);
            let dropped = Arc::new(AtomicU64::new(0));
            let writer_dropped = Arc::clone(&dropped);
            let spawned = std::thread::Builder::new()
                .name("shell-log-writer".to_string())
                .spawn(move || {
                    let stdout = std::io::stdout();
                    let mut writer = std::io::BufWriter::new(stdout.lock());
                    while let Ok(first) = receiver.recv() {
                        write_log_batch(&mut writer, &receiver, first, &writer_dropped);
                    }
                });
            match spawned {
                Ok(_) => Some(LogQueue { sender, dropped }),
                Err(_) => None,
            }
        })
        .as_ref()
}

pub(crate) fn log(level: &str, event: &str, request_id: &str) {
    let line = format!(
        "{{\"timestamp\":{},\"level\":\"{}\",\"source\":\"shell\",\"event\":\"{}\",\"request_id\":\"{}\"}}",
        unix_now().as_millis(),
        level,
        event,
        request_id
    );
    match log_queue() {
        Some(queue) => {
            queue.offer(line);
        }
        None => {
            println!("{line}");
        }
    }
}

pub(crate) fn flush_log(timeout: Duration) {
    if let Some(queue) = log_queue() {
        queue.flush(timeout);
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn full_queue_drops_and_counts_instead_of_blocking() {
        let (sender, _receiver) = sync_channel::<LogMessage>(1);
        let queue = LogQueue {
            sender,
            dropped: Arc::new(AtomicU64::new(0)),
        };
        assert!(queue.offer("first".to_string()));
        assert!(!queue.offer("second".to_string()));
        assert!(!queue.offer("third".to_string()));
        assert_eq!(queue.dropped.load(Ordering::Relaxed), 2);
    }

    #[test]
    fn writer_batch_reports_dropped_count_and_flushes() {
        let (sender, receiver) = sync_channel::<LogMessage>(8);
        let dropped = AtomicU64::new(3);
        sender
            .send(LogMessage::Line("one".to_string()))
            .unwrap();
        sender
            .send(LogMessage::Line("two".to_string()))
            .unwrap();
        let first = receiver.recv().unwrap();
        let mut out: Vec<u8> = Vec::new();
        write_log_batch(&mut out, &receiver, first, &dropped);
        let text = String::from_utf8(out).unwrap();
        assert!(text.starts_with("one\ntwo\n"));
        assert!(text.contains("log_dropped count=3"));
        assert_eq!(dropped.load(Ordering::Relaxed), 0);
    }
}
