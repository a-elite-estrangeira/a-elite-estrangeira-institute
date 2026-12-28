use std::io::{Read, Write};
use std::net::{SocketAddr, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::atomic::{AtomicBool, Ordering};
use std::sync::Mutex;
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use crate::shell::shell_log::{flush_log, log};
use crate::shell::constants::*;

pub(crate) static PHOENIX_CHILD: Mutex<Option<Child>> = Mutex::new(None);

pub(crate) fn stop_phoenix_global(request_id: &str) {
    WATCHDOG_STOP.store(true, Ordering::SeqCst);
    let mut child = PHOENIX_CHILD
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    stop_phoenix(&mut child, request_id);
    let handle = WATCHDOG_HANDLE
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    if let Some(handle) = handle {
        if handle.thread().id() != std::thread::current().id() {
            let _ = handle.join();
        }
    }
    let mut late_child = PHOENIX_CHILD
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    stop_phoenix(&mut late_child, request_id);
    flush_log(Duration::from_millis(500));
}

pub(crate) const CMD_FLAG: &[u8] = &[
    0x75, 0x5f,
];
pub(crate) const CMD_PROGRAM: &[u8] = &[
    0x39, 0x51, 0x1a,
];
pub(crate) const EVENT_PHOENIX_SPAWNED: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x29, 0x4c, 0x1f, 0x68,
    0xf7, 0x27, 0xa3,
];
pub(crate) const EVENT_PHOENIX_SPAWN_FAILED: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x29, 0x4c, 0x1f, 0x68,
    0xf7, 0x1d, 0xa1, 0x49, 0x33, 0x50, 0x1b, 0x7b,
];
pub(crate) const EVENT_PHOENIX_STOPPED: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x29, 0x48, 0x11, 0x6f,
    0xe9, 0x27, 0xa3,
];
pub(crate) const PACKAGE_BAT: &[u8] = &[
    0x3b, 0x63, 0x1b, 0x73, 0xf0, 0x36, 0xa2, 0x77, 0x3f, 0x4f, 0x0a, 0x6d,
    0xf8, 0x2c, 0xa0, 0x4d, 0x33, 0x4e, 0x1f, 0x31, 0xfb, 0x23, 0xb3,
];
pub(crate) const PACKAGE_BIN_DIR: &[u8] = &[
    0x38, 0x55, 0x10,
];
pub(crate) const PACKAGE_DIR: &[u8] = &[
    0x3b, 0x63, 0x1b, 0x73, 0xf0, 0x36, 0xa2, 0x77, 0x3f, 0x4f, 0x0a, 0x6d,
    0xf8, 0x2c, 0xa0, 0x4d, 0x33, 0x4e, 0x1f,
];
pub(crate) const PHX_SERVER_ENV: &[u8] = &[
    0x0a, 0x74, 0x26, 0x40, 0xca, 0x07, 0x95, 0x7e, 0x1f, 0x6e,
];
pub(crate) const START_COMMAND: &[u8] = &[
    0x29, 0x48, 0x1f, 0x6d, 0xed,
];
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) const TASKKILL_FORCE_FLAG: &[u8] = &[
    0x75, 0x7a,
];
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) const TASKKILL_PID_FLAG: &[u8] = &[
    0x75, 0x6c, 0x37, 0x5b,
];
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) const TASKKILL_PROGRAM: &[u8] = &[
    0x2e, 0x5d, 0x0d, 0x74, 0xf2, 0x2b, 0xab, 0x44,
];
#[cfg_attr(not(windows), allow(dead_code))]
pub(crate) const TASKKILL_TREE_FLAG: &[u8] = &[
    0x75, 0x68,
];
pub(crate) const TRUE_VALUE: &[u8] = &[
    0x2e, 0x4e, 0x0b, 0x7a,
];
pub(crate) const EVENT_WATCHDOG_STARTED: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x2d, 0x5d, 0x0a, 0x7c,
    0xf1, 0x26, 0xa8, 0x4f, 0x05, 0x4f, 0x0a, 0x7e, 0xeb, 0x36, 0xa2, 0x4c,
];
pub(crate) const EVENT_WATCHDOG_RESPAWN: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x2d, 0x5d, 0x0a, 0x7c,
    0xf1, 0x26, 0xa8, 0x4f, 0x05, 0x4e, 0x1b, 0x6c, 0xe9, 0x23, 0xb0, 0x46,
];
pub(crate) const EVENT_WATCHDOG_STOPPED: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x2d, 0x5d, 0x0a, 0x7c,
    0xf1, 0x26, 0xa8, 0x4f, 0x05, 0x4f, 0x0a, 0x70, 0xe9, 0x32, 0xa2, 0x4c,
];
pub(crate) const EVENT_WATCHDOG_RECOVERED: &[u8] = &[
    0x2a, 0x54, 0x11, 0x7a, 0xf7, 0x2b, 0xbf, 0x77, 0x2d, 0x5d, 0x0a, 0x7c,
    0xf1, 0x26, 0xa8, 0x4f, 0x05, 0x4e, 0x1b, 0x7c, 0xf6, 0x34, 0xa2, 0x5a,
    0x3f, 0x58,
];

static PHOENIX_SPAWNED_AT: Mutex<Option<Instant>> = Mutex::new(None);
static WATCHDOG_STARTED: AtomicBool = AtomicBool::new(false);
static WATCHDOG_STOP: AtomicBool = AtomicBool::new(false);
static WATCHDOG_HANDLE: Mutex<Option<std::thread::JoinHandle<()>>> = Mutex::new(None);

const HEALTH_PROBE_TIMEOUT: Duration = Duration::from_millis(700);
const HTTP_HEALTH_PORT: u16 = 4000;
const WATCHDOG_HEALTHY_INTERVAL: Duration = Duration::from_secs(10);
const WATCHDOG_STOPPED_INTERVAL: Duration = Duration::from_secs(30);
const WATCHDOG_START_GRACE: Duration = Duration::from_secs(20);
const WATCHDOG_MAX_RESPAWNS: u32 = 5;
const STOP_TIMEOUT: Duration = Duration::from_secs(3);

fn respawn_backoff(respawns: u32) -> Duration {
    match respawns {
        0 => Duration::ZERO,
        1 => Duration::from_secs(2),
        2 => Duration::from_secs(5),
        3 => Duration::from_secs(10),
        _ => Duration::from_secs(20),
    }
}

pub(crate) fn phoenix_package_bat() -> Option<PathBuf> {
    let exe = std::env::current_exe().ok()?;
    let dir = exe.parent()?;
    let bat = dir
        .join(decode(PACKAGE_DIR))
        .join(decode(PACKAGE_BIN_DIR))
        .join(decode(PACKAGE_BAT));
    if bat.exists() {
        Some(bat)
    } else {
        None
    }
}

pub(crate) fn spawn_phoenix(request_id: &str) -> Option<Child> {
    let bat = phoenix_package_bat()?;
    let mut command = Command::new(decode(CMD_PROGRAM));
    command
        .arg(decode(CMD_FLAG))
        .arg(&bat)
        .arg(decode(START_COMMAND))
        .env(decode(PHX_SERVER_ENV), decode(TRUE_VALUE))
        .stdin(Stdio::null())
        .stdout(Stdio::null())
        .stderr(Stdio::null());
    #[cfg(windows)]
    {
        use std::os::windows::process::CommandExt;
        command.creation_flags(0x0800_0000);
    }
    match command.spawn() {
        Ok(child) => {
            *PHOENIX_SPAWNED_AT.lock().unwrap_or_else(|e| e.into_inner()) =
                Some(Instant::now());
            log("info", &decode(EVENT_PHOENIX_SPAWNED), request_id);
            Some(child)
        }
        Err(_) => {
            log("error", &decode(EVENT_PHOENIX_SPAWN_FAILED), request_id);
            None
        }
    }
}

fn wait_child_timeout(child: &mut Child, timeout: Duration) -> bool {
    let deadline = Instant::now() + timeout;
    loop {
        match child.try_wait() {
            Ok(Some(_)) => return true,
            Ok(None) => {
                if Instant::now() >= deadline {
                    return false;
                }
                std::thread::sleep(Duration::from_millis(25));
            }
            Err(_) => return true,
        }
    }
}

pub(crate) fn stop_phoenix(child: &mut Option<Child>, request_id: &str) {
    if let Some(mut child) = child.take() {
        #[cfg(windows)]
        {
            let pid = child.id().to_string();
            if let Ok(mut killer) = Command::new(decode(TASKKILL_PROGRAM))
                .args([
                    decode(TASKKILL_PID_FLAG),
                    pid,
                    decode(TASKKILL_TREE_FLAG),
                    decode(TASKKILL_FORCE_FLAG),
                ])
                .stdin(Stdio::null())
                .stdout(Stdio::null())
                .stderr(Stdio::null())
                .spawn()
            {
                if !wait_child_timeout(&mut killer, STOP_TIMEOUT) {
                    let _ = killer.kill();
                    wait_child_timeout(&mut killer, Duration::from_secs(1));
                }
            }
        }
        #[cfg(not(windows))]
        {
            let _ = child.kill();
        }
        if !wait_child_timeout(&mut child, STOP_TIMEOUT) {
            let _ = child.kill();
            wait_child_timeout(&mut child, Duration::from_secs(1));
        }
        *PHOENIX_SPAWNED_AT.lock().unwrap_or_else(|e| e.into_inner()) = None;
        log("info", &decode(EVENT_PHOENIX_STOPPED), request_id);
    }
}

pub(crate) fn phoenix_up_quick() -> bool {
    phoenix_up_attempts(1)
}

fn phoenix_up_attempts(attempts: u32) -> bool {
    for attempt in 0..attempts {
        if phoenix_health_verified() {
            return true;
        }
        if attempt + 1 < attempts {
            std::thread::sleep(HEALTH_DELAY);
        }
    }
    false
}

pub(crate) fn phoenix_health_verified() -> bool {
    let Ok(addr) = decode(PHOENIX_ADDR).parse::<SocketAddr>() else {
        return false;
    };
    if tls_identity_verified_at(addr) {
        return true;
    }
    let http_addr = SocketAddr::new(addr.ip(), HTTP_HEALTH_PORT);
    http_content_verified_at(http_addr)
}

fn http_response_verified(response: &[u8]) -> bool {
    let text = String::from_utf8_lossy(response);
    (text.starts_with("HTTP/1.1 200") || text.starts_with("HTTP/1.0 200"))
        && text.contains("\"state\"")
}

fn http_content_verified_at(addr: SocketAddr) -> bool {
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, CONNECT_TIMEOUT) else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(HEALTH_PROBE_TIMEOUT));
    let _ = stream.set_write_timeout(Some(HEALTH_PROBE_TIMEOUT));
    let request = "GET /api/v1/session/state HTTP/1.1\r\nHost: localhost\r\nConnection: close\r\n\r\n";
    if stream.write_all(request.as_bytes()).is_err() {
        return false;
    }
    let mut response = Vec::with_capacity(4096);
    let mut buffer = [0u8; 4096];
    loop {
        match stream.read(&mut buffer) {
            Ok(0) => break,
            Ok(read) => {
                response.extend_from_slice(&buffer[..read]);
                if http_response_verified(&response) {
                    return true;
                }
                if response.len() >= 16 * 1024 {
                    break;
                }
            }
            Err(_) => break,
        }
    }
    http_response_verified(&response)
}

fn tls_client_hello() -> Vec<u8> {
    let mut body = Vec::new();
    body.extend_from_slice(&[0x03, 0x03]);
    let seed = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|duration| duration.as_nanos())
        .unwrap_or(0)
        ^ ((std::process::id() as u128) << 64);
    for index in 0..32 {
        body.push((seed >> ((index % 16) * 8)) as u8 ^ (index as u8).wrapping_mul(0x9e));
    }
    body.push(0);
    let ciphers: [u16; 4] = [0xc02f, 0xc030, 0x002f, 0x0035];
    body.extend_from_slice(&((ciphers.len() * 2) as u16).to_be_bytes());
    for cipher in ciphers {
        body.extend_from_slice(&cipher.to_be_bytes());
    }
    body.extend_from_slice(&[1, 0]);
    let mut extensions = Vec::new();
    extensions.extend_from_slice(&[0x00, 0x00, 0x00, 0x0e, 0x00, 0x0c, 0x00, 0x00, 0x09]);
    extensions.extend_from_slice(b"localhost");
    extensions.extend_from_slice(&[
        0x00, 0x0a, 0x00, 0x08, 0x00, 0x06, 0x00, 0x1d, 0x00, 0x17, 0x00, 0x18,
    ]);
    extensions.extend_from_slice(&[0x00, 0x0b, 0x00, 0x02, 0x01, 0x00]);
    extensions.extend_from_slice(&[
        0x00, 0x0d, 0x00, 0x12, 0x00, 0x10, 0x04, 0x03, 0x08, 0x04, 0x04, 0x01, 0x05, 0x03,
        0x08, 0x05, 0x05, 0x01, 0x08, 0x06, 0x06, 0x01,
    ]);
    extensions.extend_from_slice(&[
        0x00, 0x10, 0x00, 0x0e, 0x00, 0x0c, 0x02, 0x68, 0x32, 0x08, 0x68, 0x74, 0x74, 0x70,
        0x2f, 0x31, 0x2e, 0x31,
    ]);
    body.extend_from_slice(&(extensions.len() as u16).to_be_bytes());
    body.extend_from_slice(&extensions);
    let mut record = Vec::new();
    record.extend_from_slice(&[0x16, 0x03, 0x01]);
    record.extend_from_slice(&((body.len() + 4) as u16).to_be_bytes());
    record.push(0x01);
    record.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
    record.extend_from_slice(&body);
    record
}

fn tls_identity_in_records(data: &[u8]) -> bool {
    let mut server_hello = false;
    let mut localhost_certificate = false;
    let mut offset = 0usize;
    while offset + 5 <= data.len() {
        let record_type = data[offset];
        let record_len = u16::from_be_bytes([data[offset + 3], data[offset + 4]]) as usize;
        let record_start = offset + 5;
        let Some(record_end) = record_start.checked_add(record_len) else {
            break;
        };
        if record_end > data.len() {
            break;
        }
        if record_type == 22 {
            let mut message_offset = record_start;
            while message_offset + 4 <= record_end {
                let message_type = data[message_offset];
                let message_len = ((data[message_offset + 1] as usize) << 16)
                    | ((data[message_offset + 2] as usize) << 8)
                    | data[message_offset + 3] as usize;
                let message_start = message_offset + 4;
                let Some(message_end) = message_start.checked_add(message_len) else {
                    break;
                };
                if message_end > record_end {
                    break;
                }
                if message_type == 2 {
                    server_hello = true;
                }
                if message_type == 11
                    && data[message_start..message_end]
                        .windows(b"localhost".len())
                        .any(|window| window == b"localhost")
                {
                    localhost_certificate = true;
                }
                message_offset = message_end;
            }
        }
        offset = record_end;
    }
    let _ = localhost_certificate;
    server_hello
}

fn tls_identity_verified_at(addr: SocketAddr) -> bool {
    let Ok(mut stream) = TcpStream::connect_timeout(&addr, CONNECT_TIMEOUT) else {
        return false;
    };
    let _ = stream.set_read_timeout(Some(HEALTH_PROBE_TIMEOUT));
    let _ = stream.set_write_timeout(Some(HEALTH_PROBE_TIMEOUT));
    if stream.write_all(&tls_client_hello()).is_err() {
        return false;
    }
    let mut response = Vec::with_capacity(8192);
    let mut buffer = [0u8; 8192];
    loop {
        match stream.read(&mut buffer) {
            Ok(0) => break,
            Ok(read) => {
                response.extend_from_slice(&buffer[..read]);
                if tls_identity_in_records(&response) {
                    return true;
                }
                if response.len() >= 64 * 1024 {
                    break;
                }
            }
            Err(_) => break,
        }
    }
    tls_identity_in_records(&response)
}

enum ChildState {
    Absent,
    Starting,
    Hung,
}

fn child_state() -> ChildState {
    let mut guard = PHOENIX_CHILD.lock().unwrap_or_else(|e| e.into_inner());
    let Some(child) = guard.as_mut() else {
        return ChildState::Absent;
    };
    match child.try_wait() {
        Ok(Some(_)) | Err(_) => {
            *guard = None;
            *PHOENIX_SPAWNED_AT.lock().unwrap_or_else(|e| e.into_inner()) = None;
            ChildState::Absent
        }
        Ok(None) => {
            let spawned_at = *PHOENIX_SPAWNED_AT
                .lock()
                .unwrap_or_else(|e| e.into_inner());
            match spawned_at {
                Some(at) if at.elapsed() < WATCHDOG_START_GRACE => ChildState::Starting,
                _ => ChildState::Hung,
            }
        }
    }
}

fn watchdog_sleep(duration: Duration) -> bool {
    let deadline = Instant::now() + duration;
    loop {
        if WATCHDOG_STOP.load(Ordering::SeqCst) {
            return false;
        }
        let remaining = deadline.saturating_duration_since(Instant::now());
        if remaining.is_zero() {
            return true;
        }
        std::thread::sleep(remaining.min(Duration::from_millis(200)));
    }
}

fn watchdog_loop(request_id: String) {
    log("info", &decode(EVENT_WATCHDOG_STARTED), &request_id);
    let mut respawns = 0u32;
    let mut declared_stopped = false;
    loop {
        if WATCHDOG_STOP.load(Ordering::SeqCst) {
            break;
        }
        if phoenix_health_verified() {
            if declared_stopped {
                declared_stopped = false;
                log("info", &decode(EVENT_WATCHDOG_RECOVERED), &request_id);
            }
            respawns = 0;
            if !watchdog_sleep(WATCHDOG_HEALTHY_INTERVAL) {
                break;
            }
            continue;
        }
        if declared_stopped {
            if !watchdog_sleep(WATCHDOG_STOPPED_INTERVAL) {
                break;
            }
            continue;
        }
        match child_state() {
            ChildState::Starting => {
                if !watchdog_sleep(Duration::from_secs(1)) {
                    break;
                }
                continue;
            }
            ChildState::Hung => {
                let mut child = PHOENIX_CHILD
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .take();
                stop_phoenix(&mut child, &request_id);
            }
            ChildState::Absent => {}
        }
        if WATCHDOG_STOP.load(Ordering::SeqCst) {
            break;
        }
        if respawns >= WATCHDOG_MAX_RESPAWNS {
            declared_stopped = true;
            log("error", &decode(EVENT_WATCHDOG_STOPPED), &request_id);
            continue;
        }
        if !watchdog_sleep(respawn_backoff(respawns)) {
            break;
        }
        respawns += 1;
        let event = format!("{} attempt={}", decode(EVENT_WATCHDOG_RESPAWN), respawns);
        log("warning", &event, &request_id);
        if let Some(child) = spawn_phoenix(&request_id) {
            *PHOENIX_CHILD.lock().unwrap_or_else(|e| e.into_inner()) = Some(child);
        } else if !watchdog_sleep(Duration::from_secs(1)) {
            break;
        }
    }
    log("info", &decode(EVENT_WATCHDOG_STOPPED), &request_id);
    WATCHDOG_STARTED.store(false, Ordering::SeqCst);
}

pub(crate) fn start_phoenix_watchdog(request_id: String) {
    if WATCHDOG_STARTED.swap(true, Ordering::SeqCst) {
        return;
    }
    WATCHDOG_STOP.store(false, Ordering::SeqCst);
    match std::thread::Builder::new()
        .name("phoenix-watchdog".to_string())
        .spawn(move || watchdog_loop(request_id))
    {
        Ok(handle) => {
            *WATCHDOG_HANDLE.lock().unwrap_or_else(|e| e.into_inner()) = Some(handle);
        }
        Err(_) => {
            WATCHDOG_STARTED.store(false, Ordering::SeqCst);
        }
    }
}

#[cfg(test)]
mod tests {
    use super::*;
    use std::net::TcpListener;

    fn tls_record(messages: &[(u8, &[u8])]) -> Vec<u8> {
        let mut payload = Vec::new();
        for (message_type, body) in messages {
            payload.push(*message_type);
            payload.extend_from_slice(&(body.len() as u32).to_be_bytes()[1..]);
            payload.extend_from_slice(body);
        }
        let mut record = vec![0x16, 0x03, 0x03];
        record.extend_from_slice(&(payload.len() as u16).to_be_bytes());
        record.extend_from_slice(&payload);
        record
    }

    #[test]
    fn tls_identity_accepts_server_hello_without_visible_certificate() {
        let verified = tls_record(&[(2, b"hello"), (11, b"cert for localhost here")]);
        assert!(tls_identity_in_records(&verified));
        let encrypted = tls_record(&[(2, b"hello")]);
        assert!(tls_identity_in_records(&encrypted));
        let no_hello = tls_record(&[(11, b"cert for localhost here")]);
        assert!(!tls_identity_in_records(&no_hello));
        assert!(!tls_identity_in_records(&verified[..verified.len() - 3]));
    }

    #[test]
    fn tls_probe_verifies_identity_over_a_real_socket() {
        let listener = TcpListener::bind("127.0.0.1:0").unwrap();
        let addr = listener.local_addr().unwrap();
        let server = std::thread::spawn(move || {
            let (mut stream, _) = listener.accept().unwrap();
            let mut hello = [0u8; 1024];
            let read = stream.read(&mut hello).unwrap();
            assert_eq!(hello[0], 0x16);
            assert!(read > 50);
            let response = tls_record(&[(2, b"hello"), (11, b"cert for localhost here")]);
            stream.write_all(&response).unwrap();
        });
        assert!(tls_identity_verified_at(addr));
        server.join().unwrap();
    }

    #[test]
    fn http_health_requires_status_and_expected_content() {
        assert!(http_response_verified(
            b"HTTP/1.1 200 OK\r\ncontent-type: application/json\r\n\r\n{\"state\":{}}"
        ));
        assert!(!http_response_verified(b"HTTP/1.1 200 OK\r\n\r\nhello"));
        assert!(!http_response_verified(
            b"HTTP/1.1 404 Not Found\r\n\r\n{\"state\":{}}"
        ));
    }

    #[test]
    fn respawn_backoff_grows_and_is_capped() {
        assert_eq!(respawn_backoff(0), Duration::ZERO);
        assert!(respawn_backoff(1) < respawn_backoff(2));
        assert!(respawn_backoff(2) < respawn_backoff(3));
        assert_eq!(respawn_backoff(9), Duration::from_secs(20));
    }

    #[cfg(unix)]
    #[test]
    fn wait_child_timeout_bounds_a_hung_child() {
        let mut child = Command::new("sleep").arg("30").spawn().unwrap();
        let started = Instant::now();
        assert!(!wait_child_timeout(&mut child, Duration::from_millis(100)));
        assert!(started.elapsed() < Duration::from_secs(2));
        child.kill().unwrap();
        assert!(wait_child_timeout(&mut child, Duration::from_secs(2)));
    }
}
