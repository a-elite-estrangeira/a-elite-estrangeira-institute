#[cfg(windows)]
use std::sync::atomic::{AtomicBool, Ordering};
#[cfg(windows)]
use crate::shell::constants::*;
#[cfg(windows)]
use crate::shell::hardware_identity::{to_wide, wide_to_string};
#[cfg(windows)]
use crate::shell::security::{detonation, force_shutdown};
#[cfg(windows)]
use crate::shell::shell_log::log;
#[cfg(windows)]
use crate::shell::win32::*;

#[cfg(windows)]
pub(crate) static TEXT_DISK_UNREADABLE_LOGGED: AtomicBool = AtomicBool::new(false);

#[cfg(windows)]
pub(crate) fn check_import_table(request_id: &str) {
    unsafe {
        let base = GetModuleHandleW(std::ptr::null()) as usize;
        if base == 0 {
            return;
        }
        let e_lfanew = std::ptr::read_unaligned((base + 0x3C) as *const i32) as usize;
        if e_lfanew == 0 || e_lfanew > 4096 {
            return;
        }
        let opt = e_lfanew + 4 + 20;
        let size_image =
            std::ptr::read_unaligned((base + opt + 56) as *const u32) as usize;
        if size_image == 0 || size_image > 1_073_741_824 {
            return;
        }
        let image = std::slice::from_raw_parts(base as *const u8, size_image);
        if image.get(e_lfanew..e_lfanew + 4) != Some(b"PE\0\0".as_slice()) {
            return;
        }
        let magic = match image.get(opt..opt + 2) {
            Some(bytes) => u16::from_le_bytes(bytes.try_into().unwrap_or([0, 0])),
            None => return,
        };
        let data_dir = match magic {
            0x10b => opt + 96,
            0x20b => opt + 112,
            _ => return,
        };
        let import_rva = match image.get(data_dir + 8..data_dir + 12) {
            Some(bytes) => u32::from_le_bytes(bytes.try_into().unwrap_or([0; 4])) as usize,
            None => return,
        };
        if import_rva == 0 {
            return;
        }
        let mut desc_off = import_rva;
        for _ in 0..512 {
            let desc = match image.get(desc_off..desc_off + 20) {
                Some(bytes) => bytes,
                None => return,
            };
            let original_first_thunk =
                u32::from_le_bytes(desc[0..4].try_into().unwrap_or([0; 4]));
            let name_rva = u32::from_le_bytes(desc[12..16].try_into().unwrap_or([0; 4]));
            let first_thunk = u32::from_le_bytes(desc[16..20].try_into().unwrap_or([0; 4]));
            if original_first_thunk == 0 && name_rva == 0 && first_thunk == 0 {
                break;
            }
            if name_rva != 0 {
                let name_rva = name_rva as usize;
                if let Some(rest) = image.get(name_rva..) {
                    let end = rest.iter().position(|&c| c == 0).unwrap_or(rest.len());
                    if end > 0 {
                        if let Ok(name) = std::str::from_utf8(&rest[..end]) {
                            let wide = to_wide(name);
                            if GetModuleHandleW(wide.as_ptr()).is_null() {
                                log("warning", &decode(EVENT_IAT_IMPORT_MISSING), request_id);
                            }
                        }
                    }
                }
            }
            desc_off += 20;
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn check_import_table(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn text_section_range() -> Option<(usize, usize)> {
    unsafe {
        let base = GetModuleHandleW(std::ptr::null()) as usize;
        if base == 0 {
            return None;
        }
        let e_lfanew = std::ptr::read_unaligned((base + 0x3C) as *const i32) as usize;
        let nt = base + e_lfanew;
        let num_sections = std::ptr::read_unaligned((nt + 4 + 2) as *const u16) as usize;
        let size_optional = std::ptr::read_unaligned((nt + 4 + 16) as *const u16) as usize;
        let sections = nt + 4 + 20 + size_optional;
        for i in 0..num_sections {
            let sh = sections + i * 40;
            let name = std::slice::from_raw_parts(sh as *const u8, 8);
            if name.starts_with(b".text") {
                let va = std::ptr::read_unaligned((sh + 12) as *const u32) as usize;
                let vsize = std::ptr::read_unaligned((sh + 8) as *const u32) as usize;
                if va != 0 && vsize != 0 {
                    return Some((base + va, vsize));
                }
                return None;
            }
        }
        None
    }
}

#[cfg(windows)]
pub(crate) fn snapshot_text_section() -> Vec<u8> {
    match text_section_range() {
        Some((addr, size)) => unsafe {
            std::slice::from_raw_parts(addr as *const u8, size).to_vec()
        },
        None => Vec::new(),
    }
}

#[cfg(not(windows))]
pub(crate) fn snapshot_text_section() -> Vec<u8> {
    Vec::new()
}

#[cfg(windows)]
pub(crate) fn check_text_integrity(baseline: &[u8], request_id: &str) {
    if baseline.is_empty() {
        return;
    }
    match text_section_range() {
        Some((addr, size)) => {
            if size != baseline.len() {
                log("warning", &decode(EVENT_TEXT_MODIFIED), request_id);
                detonation("text_section_size_changed", request_id);
            }
            let current = unsafe { std::slice::from_raw_parts(addr as *const u8, size) };
            if current != baseline {
                log("warning", &decode(EVENT_TEXT_MODIFIED), request_id);
                detonation("text_section_modified", request_id);
            }
        }
        None => {
            log("warning", &decode(EVENT_TEXT_MODIFIED), request_id);
            force_shutdown("text_section_unknown", request_id);
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn check_text_integrity(_baseline: &[u8], _request_id: &str) {}

#[cfg(windows)]
pub(crate) fn read_text_from_disk() -> Option<Vec<u8>> {
    let exe_path = unsafe {
        let mut buf = [0u16; 260];
        let len = GetModuleFileNameW(std::ptr::null_mut(), buf.as_mut_ptr(), 260);
        if len == 0 {
            return None;
        }
        wide_to_string(&buf)
    };
    let bytes = std::fs::read(&exe_path).ok()?;
    let e_lfanew =
        u32::from_le_bytes(bytes.get(0x3C..0x40)?.try_into().ok()?) as usize;
    let nt = e_lfanew;
    if bytes.get(nt..nt + 4)? != b"PE\0\0" {
        return None;
    }
    let num_sections =
        u16::from_le_bytes(bytes.get(nt + 6..nt + 8)?.try_into().ok()?) as usize;
    let size_optional =
        u16::from_le_bytes(bytes.get(nt + 20..nt + 22)?.try_into().ok()?) as usize;
    let sections = nt + 4 + 20 + size_optional;
    if bytes.len() < sections + num_sections * 40 {
        return None;
    }
    for i in 0..num_sections {
        let sh = sections + i * 40;
        let name = bytes.get(sh..sh + 8)?;
        if name.starts_with(b".text") {
            let vsize =
                u32::from_le_bytes(bytes.get(sh + 8..sh + 12)?.try_into().ok()?) as usize;
            let ptr_raw =
                u32::from_le_bytes(bytes.get(sh + 20..sh + 24)?.try_into().ok()?) as usize;
            if vsize == 0 || ptr_raw == 0 {
                return None;
            }
            if bytes.len() < ptr_raw + vsize {
                return None;
            }
            return Some(bytes[ptr_raw..ptr_raw + vsize].to_vec());
        }
    }
    None
}

#[cfg(windows)]
pub(crate) fn check_text_on_disk(baseline: &[u8], request_id: &str) {
    if baseline.is_empty() {
        return;
    }
    match read_text_from_disk() {
        Some(disk) => {
            if disk.as_slice() != baseline {
                log("warning", &decode(EVENT_TEXT_DISK_MISMATCH), request_id);
                detonation("text_disk_mismatch", request_id);
            }
        }
        None => {
            if !TEXT_DISK_UNREADABLE_LOGGED.swap(true, Ordering::Relaxed) {
                log("warning", &decode(EVENT_TEXT_DISK_UNREADABLE), request_id);
            }
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn check_text_on_disk(_baseline: &[u8], _request_id: &str) {}
