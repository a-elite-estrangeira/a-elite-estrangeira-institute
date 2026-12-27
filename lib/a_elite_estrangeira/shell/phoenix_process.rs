use std::net::{SocketAddr, TcpStream};
use std::path::PathBuf;
use std::process::{Child, Command, Stdio};
use std::sync::Mutex;
use crate::shell::util::log;
use crate::shell::constants::*;

pub(crate) static PHOENIX_CHILD: Mutex<Option<Child>> = Mutex::new(None);

pub(crate) fn stop_phoenix_global(request_id: &str) {
    let mut child = PHOENIX_CHILD
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .take();
    stop_phoenix(&mut child, request_id);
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
pub(crate) const TASKKILL_FORCE_FLAG: &[u8] = &[
    0x75, 0x7a,
];
pub(crate) const TASKKILL_PID_FLAG: &[u8] = &[
    0x75, 0x6c, 0x37, 0x5b,
];
pub(crate) const TASKKILL_PROGRAM: &[u8] = &[
    0x2e, 0x5d, 0x0d, 0x74, 0xf2, 0x2b, 0xab, 0x44,
];
pub(crate) const TASKKILL_TREE_FLAG: &[u8] = &[
    0x75, 0x68,
];
pub(crate) const TRUE_VALUE: &[u8] = &[
    0x2e, 0x4e, 0x0b, 0x7a,
];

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
            log("info", &decode(EVENT_PHOENIX_SPAWNED), request_id);
            Some(child)
        }
        Err(_) => {
            log("error", &decode(EVENT_PHOENIX_SPAWN_FAILED), request_id);
            None
        }
    }
}

pub(crate) fn stop_phoenix(child: &mut Option<Child>, request_id: &str) {
    if let Some(mut child) = child.take() {
        let pid = child.id().to_string();
        let _ = Command::new(decode(TASKKILL_PROGRAM))
            .args([decode(TASKKILL_PID_FLAG), pid, decode(TASKKILL_TREE_FLAG), decode(TASKKILL_FORCE_FLAG)])
            .stdin(Stdio::null())
            .stdout(Stdio::null())
            .stderr(Stdio::null())
            .status();
        let _ = child.wait();
        log("info", &decode(EVENT_PHOENIX_STOPPED), request_id);
    }
}

pub(crate) fn phoenix_up() -> bool {
    phoenix_up_attempts(HEALTH_ATTEMPTS)
}

pub(crate) fn phoenix_up_quick() -> bool {
    phoenix_up_attempts(1)
}

fn phoenix_up_attempts(attempts: u32) -> bool {
    let Ok(addr) = decode(PHOENIX_ADDR).parse::<SocketAddr>() else {
        return false;
    };
    for _ in 0..attempts {
        if TcpStream::connect_timeout(&addr, CONNECT_TIMEOUT).is_ok() {
            return true;
        }
        std::thread::sleep(HEALTH_DELAY);
    }
    false
}
