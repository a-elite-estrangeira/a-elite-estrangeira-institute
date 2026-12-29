#[cfg(windows)]
use std::collections::HashSet;
#[cfg(windows)]
use crate::shell::constants::*;
#[cfg(windows)]
use crate::shell::module_checks::{close_handle, loaded_module_ranges};
#[cfg(windows)]
use crate::shell::security::detonation;
#[cfg(windows)]
use crate::shell::shell_log::log;
#[cfg(windows)]
use crate::shell::win32::*;

#[cfg(windows)]
pub(crate) fn check_thread_starts(request_id: &str) {
    let ranges = loaded_module_ranges(request_id);
    if ranges.is_empty() {
        return;
    }
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(0x00000004, GetCurrentProcessId());
        if snapshot.is_null() || snapshot as isize == -1 {
            log("warning", &decode(EVENT_SNAPSHOT_FAILED), request_id);
            return;
        }
        let mut entry = ThreadEntry32 {
            dw_size: std::mem::size_of::<ThreadEntry32>() as u32,
            cnt_usage: 0,
            th32_thread_id: 0,
            th32_owner_process_id: 0,
            tp_base_pri: 0,
            tp_delta_pri: 0,
            dw_flags: 0,
        };
        if Thread32First(snapshot, &mut entry) == 0 {
            log("warning", &decode(EVENT_THREAD_ENUM_FAILED), request_id);
            close_handle(snapshot, request_id);
            return;
        }
        loop {
            if entry.th32_owner_process_id == GetCurrentProcessId() {
                let thread = OpenThread(0x0040, 0, entry.th32_thread_id);
                if !thread.is_null() {
                    let mut start: *mut std::ffi::c_void = std::ptr::null_mut();
                    let status = NtQueryInformationThread(
                        thread,
                        9,
                        &mut start as *mut _ as *mut std::ffi::c_void,
                        std::mem::size_of::<*mut std::ffi::c_void>() as u32,
                        std::ptr::null_mut(),
                    );
                    if status == 0 {
                        let addr = start as usize;
                        let inside = ranges.iter().any(|&(base, end)| addr >= base && addr < end);
                        if !inside {
                            log("warning", &decode(EVENT_UNEXPECTED_THREAD_START), request_id);
                            close_handle(thread, request_id);
                            detonation("thread_start_outside_modules", request_id);
                        }
                    }
                    close_handle(thread, request_id);
                }
            }
            if Thread32Next(snapshot, &mut entry) == 0 {
                break;
            }
        }
        close_handle(snapshot, request_id);
    }
}

#[cfg(not(windows))]
pub(crate) fn check_thread_starts(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn system_thread_ids() -> Option<HashSet<u32>> {
    unsafe {
        let mut needed: u32 = 0;
        let status = NtQuerySystemInformation(
            5,
            std::ptr::null_mut(),
            0,
            &mut needed,
        );
        if needed == 0 || needed > 64 * 1024 * 1024 {
            return None;
        }
        let _ = status;
        let mut buf = vec![0u8; needed as usize];
        let status = NtQuerySystemInformation(
            5,
            buf.as_mut_ptr() as *mut std::ffi::c_void,
            needed,
            std::ptr::null_mut(),
        );
        if status != 0 {
            return None;
        }
        let pid = GetCurrentProcessId();
        let mut ids = HashSet::new();
        let mut off: usize = 0;
        loop {
            let entry = buf.get(off..)?;
            let next = u32::from_le_bytes(entry.get(0..4)?.try_into().ok()?) as usize;
            let num_threads = u32::from_le_bytes(entry.get(4..8)?.try_into().ok()?) as usize;
            let entry_pid = u64::from_le_bytes(entry.get(80..88)?.try_into().ok()?) as u32;
            if entry_pid == pid {
                for i in 0..num_threads {
                    let thread_off = 248 + i * 80;
                    let thread = entry.get(thread_off..)?;
                    let tid = u64::from_le_bytes(thread.get(48..56)?.try_into().ok()?) as u32;
                    ids.insert(tid);
                }
                return Some(ids);
            }
            if next == 0 {
                return None;
            }
            off += next;
        }
    }
}

#[cfg(windows)]
pub(crate) fn toolhelp_thread_ids(request_id: &str) -> HashSet<u32> {
    let mut ids = HashSet::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(0x00000004, GetCurrentProcessId());
        if snapshot.is_null() || snapshot as isize == -1 {
            return ids;
        }
        let mut entry = ThreadEntry32 {
            dw_size: std::mem::size_of::<ThreadEntry32>() as u32,
            cnt_usage: 0,
            th32_thread_id: 0,
            th32_owner_process_id: 0,
            tp_base_pri: 0,
            tp_delta_pri: 0,
            dw_flags: 0,
        };
        if Thread32First(snapshot, &mut entry) != 0 {
            loop {
                if entry.th32_owner_process_id == GetCurrentProcessId() {
                    ids.insert(entry.th32_thread_id);
                }
                if Thread32Next(snapshot, &mut entry) == 0 {
                    break;
                }
            }
        }
        close_handle(snapshot, request_id);
    }
    ids
}

#[cfg(windows)]
pub(crate) fn check_thread_enumeration_cross(request_id: &str) {
    let toolhelp_ids = toolhelp_thread_ids(request_id);
    if toolhelp_ids.is_empty() {
        return;
    }
    match system_thread_ids() {
        Some(system_ids) => {
            if toolhelp_ids != system_ids {
                log("warning", &decode(EVENT_THREAD_ENUM_MISMATCH), request_id);
            }
        }
        None => {}
    }
}

#[cfg(not(windows))]
pub(crate) fn check_thread_enumeration_cross(_request_id: &str) {}
