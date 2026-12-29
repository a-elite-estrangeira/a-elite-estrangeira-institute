#[cfg(windows)]
use std::collections::HashSet;
#[cfg(windows)]
use crate::shell::constants::*;
#[cfg(windows)]
use crate::shell::hardware_identity::{to_wide, wide_to_string};
#[cfg(windows)]
use crate::shell::shell_log::log;
#[cfg(windows)]
use crate::shell::win32::*;

#[cfg(windows)]
pub(crate) fn allowed_module_prefixes() -> Vec<String> {
    let mut prefixes = Vec::new();
    unsafe {
        let mut buf = [0u16; 260];
        if GetWindowsDirectoryW(buf.as_mut_ptr(), 260) > 0 {
            prefixes.push(wide_to_string(&buf));
        }
        for name in ["ProgramFiles", "ProgramFiles(x86)"] {
            let wname = to_wide(name);
            let mut pbuf = [0u16; 260];
            if GetEnvironmentVariableW(wname.as_ptr(), pbuf.as_mut_ptr(), 260) > 0 {
                prefixes.push(wide_to_string(&pbuf));
            }
        }
        let mut ebuf = [0u16; 260];
        if GetModuleFileNameW(std::ptr::null_mut(), ebuf.as_mut_ptr(), 260) > 0 {
            let exe = wide_to_string(&ebuf);
            if let Some(pos) = exe.rfind('\\') {
                prefixes.push(exe[..pos].to_string());
            }
        }
    }
    prefixes
        .into_iter()
        .map(|mut p| {
            if !p.ends_with('\\') {
                p.push('\\');
            }
            p.to_lowercase()
        })
        .collect()
}

#[cfg(windows)]
pub(crate) fn module_path_allowed(path: &str, allowed: &[String]) -> bool {
    let lower = path.to_lowercase();
    allowed.iter().any(|prefix| lower.starts_with(prefix))
}

#[cfg(windows)]
pub(crate) fn close_handle(handle: *mut std::ffi::c_void, request_id: &str) {
    unsafe {
        if CloseHandle(handle) == 0 {
            log("warning", &decode(EVENT_HANDLE_CLOSE_FAILED), request_id);
        }
    }
}

#[cfg(windows)]
pub(crate) fn check_loaded_modules(request_id: &str) {
    let allowed = allowed_module_prefixes();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(0x00000008, GetCurrentProcessId());
        if snapshot.is_null() || snapshot as isize == -1 {
            log("warning", &decode(EVENT_SNAPSHOT_FAILED), request_id);
            return;
        }
        let mut entry = ModuleEntry32W {
            dw_size: std::mem::size_of::<ModuleEntry32W>() as u32,
            th32_module_id: 0,
            th32_process_id: 0,
            glblcnt_usage: 0,
            proccnt_usage: 0,
            mod_base_addr: std::ptr::null_mut(),
            mod_base_size: 0,
            h_module: std::ptr::null_mut(),
            sz_module: [0; 256],
            sz_exe_path: [0; 260],
        };
        if Module32FirstW(snapshot, &mut entry) == 0 {
            log("warning", &decode(EVENT_MODULE_ENUM_FAILED), request_id);
            close_handle(snapshot, request_id);
            return;
        }
        loop {
            let path = wide_to_string(&entry.sz_exe_path);
            if !path.is_empty() && !module_path_allowed(&path, &allowed) {
                log("warning", &decode(EVENT_UNEXPECTED_MODULE), request_id);
                break;
            }
            if Module32NextW(snapshot, &mut entry) == 0 {
                break;
            }
        }
        close_handle(snapshot, request_id);
    }
}

#[cfg(not(windows))]
pub(crate) fn check_loaded_modules(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn loaded_module_ranges(request_id: &str) -> Vec<(usize, usize)> {
    let mut ranges = Vec::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(0x00000008, GetCurrentProcessId());
        if snapshot.is_null() || snapshot as isize == -1 {
            return ranges;
        }
        let mut entry = ModuleEntry32W {
            dw_size: std::mem::size_of::<ModuleEntry32W>() as u32,
            th32_module_id: 0,
            th32_process_id: 0,
            glblcnt_usage: 0,
            proccnt_usage: 0,
            mod_base_addr: std::ptr::null_mut(),
            mod_base_size: 0,
            h_module: std::ptr::null_mut(),
            sz_module: [0; 256],
            sz_exe_path: [0; 260],
        };
        if Module32FirstW(snapshot, &mut entry) != 0 {
            loop {
                let base = entry.mod_base_addr as usize;
                let size = entry.mod_base_size as usize;
                if base != 0 && size != 0 {
                    ranges.push((base, base + size));
                }
                if Module32NextW(snapshot, &mut entry) == 0 {
                    break;
                }
            }
        }
        close_handle(snapshot, request_id);
    }
    ranges
}

#[cfg(windows)]
pub(crate) fn loaded_module_basenames(request_id: &str) -> Vec<String> {
    let mut names = Vec::new();
    unsafe {
        let snapshot = CreateToolhelp32Snapshot(0x00000008, GetCurrentProcessId());
        if snapshot.is_null() || snapshot as isize == -1 {
            return names;
        }
        let mut entry = ModuleEntry32W {
            dw_size: std::mem::size_of::<ModuleEntry32W>() as u32,
            th32_module_id: 0,
            th32_process_id: 0,
            glblcnt_usage: 0,
            proccnt_usage: 0,
            mod_base_addr: std::ptr::null_mut(),
            mod_base_size: 0,
            h_module: std::ptr::null_mut(),
            sz_module: [0; 256],
            sz_exe_path: [0; 260],
        };
        if Module32FirstW(snapshot, &mut entry) != 0 {
            loop {
                let name = wide_to_string(&entry.sz_module);
                if !name.is_empty() {
                    names.push(name);
                }
                if Module32NextW(snapshot, &mut entry) == 0 {
                    break;
                }
            }
        }
        close_handle(snapshot, request_id);
    }
    names
}

#[cfg(windows)]
pub(crate) fn log_component_inventory(request_id: &str) {
    for _ in loaded_module_basenames(request_id) {
        log("info", &decode(EVENT_COMPONENT_INVENTORY), request_id);
    }
}

#[cfg(not(windows))]
pub(crate) fn log_component_inventory(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn peb_module_bases() -> Option<HashSet<usize>> {
    unsafe {
        let mut pbi = [0u8; 48];
        let status = NtQueryInformationProcess(
            GetCurrentProcess(),
            0,
            pbi.as_mut_ptr() as *mut std::ffi::c_void,
            pbi.len() as u32,
            std::ptr::null_mut(),
        );
        if status != 0 {
            return None;
        }
        let peb = u64::from_le_bytes(pbi[8..16].try_into().ok()?) as usize;
        if peb == 0 {
            return None;
        }
        let ldr = std::ptr::read_unaligned((peb + 0x18) as *const usize);
        if ldr == 0 {
            return None;
        }
        let head = ldr + 0x10;
        let mut bases = HashSet::new();
        let mut link = std::ptr::read_unaligned(head as *const usize);
        for _ in 0..4096 {
            if link == 0 || link == head {
                break;
            }
            let dll_base = std::ptr::read_unaligned((link + 0x30) as *const usize);
            if dll_base != 0 {
                bases.insert(dll_base);
            }
            link = std::ptr::read_unaligned(link as *const usize);
        }
        if bases.is_empty() {
            return None;
        }
        Some(bases)
    }
}

#[cfg(windows)]
pub(crate) fn check_module_enumeration_cross(request_id: &str) {
    let toolhelp_bases: HashSet<usize> = loaded_module_ranges(request_id)
        .into_iter()
        .map(|(base, _end)| base)
        .collect();
    if toolhelp_bases.is_empty() {
        return;
    }
    match peb_module_bases() {
        Some(peb_bases) => {
            if toolhelp_bases != peb_bases {
                log("warning", &decode(EVENT_MODULE_ENUM_MISMATCH), request_id);
            }
        }
        None => {}
    }
}

#[cfg(not(windows))]
pub(crate) fn check_module_enumeration_cross(_request_id: &str) {}
