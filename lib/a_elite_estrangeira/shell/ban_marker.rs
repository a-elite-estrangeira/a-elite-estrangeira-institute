use std::io::Write;
use std::path::PathBuf;
use std::process;
use crate::shell::classification::*;
use crate::shell::constants::*;
use crate::shell::crypto::ct_eq;
use crate::shell::security::{force_shutdown, hardware_fingerprints};
#[cfg(windows)]
use crate::shell::security::to_wide;
use crate::shell::shell_log::{log, unix_now};
#[cfg(windows)]
use crate::shell::win32::*;

#[cfg(windows)]
pub(crate) fn record_ban_marker(fingerprint: &str, request_id: &str) -> bool {
    unsafe {
        let wide_key = to_wide(&decode(BAN_KEY_PATH));
        let mut key: *mut std::ffi::c_void = std::ptr::null_mut();
        let hkcu = 0x80000001usize as *mut std::ffi::c_void;
        if RegCreateKeyExW(
            hkcu,
            wide_key.as_ptr(),
            0,
            std::ptr::null_mut(),
            0,
            0x20006,
            std::ptr::null_mut(),
            &mut key,
            std::ptr::null_mut(),
        ) != 0
        {
            return false;
        }
        let wide_name = to_wide(&decode(BAN_VALUE_NAME));
        let wide_value = to_wide(fingerprint);
        let ok = RegSetValueExW(
            key,
            wide_name.as_ptr(),
            0,
            1,
            wide_value.as_ptr() as *const u8,
            (wide_value.len() * 2) as u32,
        ) == 0;
        if RegCloseKey(key) != 0 {
            log("warning", &decode(EVENT_HANDLE_CLOSE_FAILED), request_id);
        }
        ok
    }
}

#[cfg(windows)]
pub(crate) fn read_ban_marker(request_id: &str) -> Option<String> {
    unsafe {
        let wide_key = to_wide(&decode(BAN_KEY_PATH));
        let mut key: *mut std::ffi::c_void = std::ptr::null_mut();
        let hkcu = 0x80000001usize as *mut std::ffi::c_void;
        if RegOpenKeyExW(hkcu, wide_key.as_ptr(), 0, 0x20019, &mut key) != 0 {
            return None;
        }
        let wide_name = to_wide(&decode(BAN_VALUE_NAME));
        let mut buf = vec![0u16; 1024];
        let mut size: u32 = (buf.len() * 2) as u32;
        let status = RegQueryValueExW(
            key,
            wide_name.as_ptr(),
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            buf.as_mut_ptr() as *mut u8,
            &mut size,
        );
        if RegCloseKey(key) != 0 {
            log("warning", &decode(EVENT_HANDLE_CLOSE_FAILED), request_id);
        }
        if status != 0 {
            return None;
        }
        let len = (size as usize / 2).min(buf.len());
        let end = buf[..len].iter().position(|&c| c == 0).unwrap_or(len);
        let value = String::from_utf16_lossy(&buf[..end]);
        if value.is_empty() {
            None
        } else {
            Some(value)
        }
    }
}

#[cfg(windows)]
pub(crate) fn delete_ban_marker(request_id: &str) -> bool {
    unsafe {
        let wide_key = to_wide(&decode(BAN_KEY_PATH));
        let mut key: *mut std::ffi::c_void = std::ptr::null_mut();
        let hkcu = 0x80000001usize as *mut std::ffi::c_void;
        if RegOpenKeyExW(hkcu, wide_key.as_ptr(), 0, 0x20006, &mut key) != 0 {
            return false;
        }
        let wide_name = to_wide(&decode(BAN_VALUE_NAME));
        let ok = RegDeleteValueW(key, wide_name.as_ptr()) == 0;
        if RegCloseKey(key) != 0 {
            log("warning", &decode(EVENT_HANDLE_CLOSE_FAILED), request_id);
        }
        ok
    }
}

#[allow(dead_code)]
pub(crate) fn ban_marker_path() -> Option<PathBuf> {
    let home = env_or_empty("HOME");
    if cfg!(target_os = "macos") {
        if home.is_empty() {
            return None;
        }
        return Some(
            PathBuf::from(home)
                .join("Library")
                .join("Application Support")
                .join("A Elite Estrangeira")
                .join("ban-marker"),
        );
    }
    let state = env_or_empty("XDG_STATE_HOME");
    if !state.is_empty() && std::path::Path::new(&state).is_absolute() {
        return Some(
            PathBuf::from(state)
                .join("a-elite-estrangeira")
                .join("ban-marker"),
        );
    }
    if home.is_empty() {
        return None;
    }
    Some(
        PathBuf::from(home)
            .join(".local")
            .join("state")
            .join("a-elite-estrangeira")
            .join("ban-marker"),
    )
}

#[allow(dead_code)]
pub(crate) fn write_marker_file(path: &std::path::Path, content: &str) -> bool {
    let Some(parent) = path.parent() else {
        return false;
    };
    if std::fs::create_dir_all(parent).is_err() {
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(parent, std::fs::Permissions::from_mode(0o700));
    }
    let temp = parent.join(format!(
        ".ban-marker.tmp-{}-{}",
        process::id(),
        unix_now().as_nanos()
    ));
    let mut options = std::fs::OpenOptions::new();
    options.write(true).create_new(true);
    #[cfg(unix)]
    {
        use std::os::unix::fs::OpenOptionsExt;
        options.mode(0o600);
    }
    let written = options
        .open(&temp)
        .and_then(|mut file| {
            file.write_all(content.as_bytes())?;
            file.write_all(b"\n")?;
            file.sync_all()
        })
        .is_ok();
    if !written {
        let _ = std::fs::remove_file(&temp);
        return false;
    }
    if std::fs::rename(&temp, path).is_err() {
        let _ = std::fs::remove_file(&temp);
        return false;
    }
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let _ = std::fs::set_permissions(path, std::fs::Permissions::from_mode(0o600));
    }
    if let Ok(dir) = std::fs::File::open(parent) {
        let _ = dir.sync_all();
    }
    true
}

#[allow(dead_code)]
pub(crate) fn read_marker_file(path: &std::path::Path) -> Option<String> {
    match std::fs::read(path) {
        Err(error) if error.kind() == std::io::ErrorKind::NotFound => None,
        Err(_) => Some("invalid-marker".to_string()),
        Ok(bytes) if bytes.len() > 4096 => Some("invalid-marker".to_string()),
        Ok(bytes) => match String::from_utf8(bytes) {
            Ok(text) => {
                let trimmed = text.trim();
                if trimmed.is_empty() {
                    None
                } else {
                    Some(trimmed.to_string())
                }
            }
            Err(_) => Some("invalid-marker".to_string()),
        },
    }
}

#[allow(dead_code)]
pub(crate) fn delete_marker_file(path: &std::path::Path) -> bool {
    match std::fs::remove_file(path) {
        Ok(()) => true,
        Err(error) => error.kind() == std::io::ErrorKind::NotFound,
    }
}

#[allow(dead_code)]
pub(crate) fn record_ban_marker_unix(fingerprint: &str, _request_id: &str) -> bool {
    match ban_marker_path() {
        Some(path) => write_marker_file(&path, fingerprint),
        None => false,
    }
}

#[allow(dead_code)]
pub(crate) fn read_ban_marker_unix(_request_id: &str) -> Option<String> {
    ban_marker_path().and_then(|path| read_marker_file(&path))
}

#[allow(dead_code)]
pub(crate) fn delete_ban_marker_unix(_request_id: &str) -> bool {
    match ban_marker_path() {
        Some(path) => delete_marker_file(&path),
        None => false,
    }
}

#[cfg(unix)]
pub(crate) fn record_ban_marker(fingerprint: &str, request_id: &str) -> bool {
    record_ban_marker_unix(fingerprint, request_id)
}

#[cfg(unix)]
pub(crate) fn read_ban_marker(request_id: &str) -> Option<String> {
    read_ban_marker_unix(request_id)
}

#[cfg(unix)]
pub(crate) fn delete_ban_marker(request_id: &str) -> bool {
    delete_ban_marker_unix(request_id)
}

#[cfg(not(any(windows, unix)))]
pub(crate) fn record_ban_marker(_fingerprint: &str, _request_id: &str) -> bool {
    false
}

#[cfg(not(any(windows, unix)))]
pub(crate) fn read_ban_marker(_request_id: &str) -> Option<String> {
    None
}

#[cfg(not(any(windows, unix)))]
pub(crate) fn delete_ban_marker(_request_id: &str) -> bool {
    false
}

pub(crate) fn marker_pepper() -> String {
    let pepper = env_or_empty("MARKER_PEPPER");
    if pepper.is_empty() {
        env_or_empty("FINGERPRINT_PEPPER")
    } else {
        pepper
    }
}

pub(crate) fn recovery_accepted(fp_v2: &str) -> bool {
    recovery_token_valid(
        &env_or_empty("RECOVERY_TOKEN"),
        &env_or_empty("RECOVERY_SECRET"),
        fp_v2,
        unix_now().as_secs(),
    )
}

pub(crate) fn hardware_banned(request_id: &str) -> bool {
    let Some(marker) = read_ban_marker(request_id) else {
        return false;
    };
    let Some((fp_v1, fp_v2)) = hardware_fingerprints(request_id) else {
        force_shutdown("fingerprint_unknown_with_marker", request_id);
    };
    let pepper = marker_pepper();
    let legacy_match = ct_eq(&marker, &fp_v1);
    let v2 = parse_marker_v2(&marker, &pepper);
    let v2_match = v2.as_ref().is_some_and(|(fp, _, _)| ct_eq(fp, &fp_v2));
    if legacy_match || v2_match {
        if recovery_accepted(&fp_v2) && delete_ban_marker(request_id) {
            log("warning", "ban_marker_recovered", request_id);
            return false;
        }
        if legacy_match {
            let migrated = marker_v2(&fp_v2, "legacy_migration", unix_now().as_secs(), &pepper);
            let _ = record_ban_marker(&migrated, request_id);
        }
        let event = format!("{} fp_v2={}", decode(EVENT_HARDWARE_BANNED), fp_v2);
        log("warning", &event, request_id);
        return true;
    }
    if v2.is_some() {
        log("warning", "ban_marker_other_hardware", request_id);
        return false;
    }
    if recovery_accepted(&fp_v2) && delete_ban_marker(request_id) {
        log("warning", "ban_marker_recovered", request_id);
        return false;
    }
    force_shutdown("ban_marker_invalid_unknown", request_id)
}
