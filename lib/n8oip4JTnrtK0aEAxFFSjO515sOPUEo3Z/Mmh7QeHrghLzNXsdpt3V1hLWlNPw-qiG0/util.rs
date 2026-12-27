use std::io::Write;
use std::time::{Duration, SystemTime, UNIX_EPOCH};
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

pub(crate) fn log(level: &str, event: &str, request_id: &str) {
    let line = format!(
        "{{\"timestamp\":{},\"level\":\"{}\",\"source\":\"shell\",\"event\":\"{}\",\"request_id\":\"{}\"}}",
        unix_now().as_millis(),
        level,
        event,
        request_id
    );
    println!("{line}");
    let _ = std::io::stdout().flush();
}
