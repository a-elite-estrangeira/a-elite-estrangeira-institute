#[cfg(windows)]
use std::collections::HashSet;
use std::process;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
#[cfg(windows)]
use std::time::Instant;
use crate::shell::shell_log::{log, unix_now};
use crate::shell::phoenix_process::stop_phoenix_global;
use crate::shell::classification::*;
use crate::shell::constants::*;
#[cfg(windows)]
use crate::shell::win32::*;

pub(crate) use crate::shell::ban_marker::{hardware_banned, marker_pepper, record_ban_marker};
pub(crate) use crate::shell::hardware_identity::{hardware_fingerprints, virtual_machine_verdict};
#[cfg(windows)]
pub(crate) use crate::shell::hardware_identity::{random_128_hex, to_wide, wide_to_string};
#[cfg(test)]
pub(crate) use crate::shell::ban_marker::{
    delete_marker_file, read_marker_file, write_marker_file,
};

pub(crate) static SHUTDOWN_STARTED: AtomicBool = AtomicBool::new(false);

#[cfg(windows)]
pub(crate) static TEXT_DISK_UNREADABLE_LOGGED: AtomicBool = AtomicBool::new(false);

pub(crate) static LAST_CHECK_THREAD_DIED_LOG_MS: AtomicU64 = AtomicU64::new(0);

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

#[cfg(windows)]
pub(crate) fn check_outbound_connections(request_id: &str) {
    unsafe {
        let mut size: u32 = 0;
        let ret = GetExtendedTcpTable(
            std::ptr::null_mut(),
            &mut size,
            0,
            2,
            4,
            0,
        );
        if ret != 122 || size == 0 {
            return;
        }
        let mut buf = vec![0u8; size as usize];
        let ret = GetExtendedTcpTable(
            buf.as_mut_ptr() as *mut std::ffi::c_void,
            &mut size,
            0,
            2,
            4,
            0,
        );
        if ret != 0 {
            return;
        }
        let table = &*(buf.as_ptr() as *const TcpTableOwnerPid);
        let num = table.num_entries as usize;
        let pid = GetCurrentProcessId();
        let row_size = std::mem::size_of::<TcpRowOwnerPid>();
        let mut count = 0usize;
        for i in 0..num {
            let off = 4 + i * row_size;
            if off + row_size > buf.len() {
                break;
            }
            let row_ptr = buf.as_ptr().add(off) as *const TcpRowOwnerPid;
            let row = std::ptr::read_unaligned(row_ptr);
            if row.owning_pid == pid && row.state == 5 {
                count += 1;
            }
        }
        for _ in 0..count {
            log("info", &decode(EVENT_OUTBOUND_CONNECTION), request_id);
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn check_outbound_connections(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn check_exec_memory_outside_modules(request_id: &str) {
    let ranges = loaded_module_ranges(request_id);
    if ranges.is_empty() {
        return;
    }
    unsafe {
        let mut address: usize = 0;
        loop {
            let mut mbi = MemoryBasicInformation {
                base_address: std::ptr::null_mut(),
                allocation_base: std::ptr::null_mut(),
                allocation_protect: 0,
                partition_id: 0,
                region_size: 0,
                state: 0,
                protect: 0,
                mem_type: 0,
            };
            let ret = VirtualQuery(
                address as *const std::ffi::c_void,
                &mut mbi,
                std::mem::size_of::<MemoryBasicInformation>(),
            );
            if ret == 0 || mbi.region_size == 0 {
                break;
            }
            if mbi.state == 0x1000 && mbi.protect & 0xF0 != 0 {
                let base = mbi.base_address as usize;
                let inside = ranges.iter().any(|&(mbase, mend)| base >= mbase && base < mend);
                if !inside {
                    log("warning", &decode(EVENT_EXEC_MEMORY_OUTSIDE_MODULE), request_id);
                    force_shutdown("exec_memory_outside_modules_unknown", request_id);
                }
            }
            address = (mbi.base_address as usize).saturating_add(mbi.region_size);
            if address == 0 {
                break;
            }
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn check_exec_memory_outside_modules(_request_id: &str) {}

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

#[cfg(windows)]
pub(crate) fn registry_key_exists(sub_key: &str, request_id: &str) -> bool {
    unsafe {
        let wide = to_wide(sub_key);
        let mut key: *mut std::ffi::c_void = std::ptr::null_mut();
        let hklm = 0x80000002usize as *mut std::ffi::c_void;
        let status = RegOpenKeyExW(hklm, wide.as_ptr(), 0, 0x20019, &mut key);
        if status != 0 {
            return false;
        }
        if RegCloseKey(key) != 0 {
            log("warning", &decode(EVENT_HANDLE_CLOSE_FAILED), request_id);
        }
        true
    }
}

#[cfg(windows)]
pub(crate) fn check_ifeo(request_id: &str) -> bool {
    let ifeo = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Image File Execution Options\\a_elite_estrangeira.exe";
    let silent = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\SilentProcessExit\\a_elite_estrangeira.exe";
    if registry_key_exists(ifeo, request_id) || registry_key_exists(silent, request_id) {
        log("warning", &decode(EVENT_UNEXPECTED_IFEO), request_id);
        return true;
    }
    false
}

#[cfg(not(windows))]
pub(crate) fn check_ifeo(_request_id: &str) -> bool {
    false
}

#[cfg(windows)]
pub(crate) fn registry_string_value(key_path: &str, value_name: &str, request_id: &str) -> Option<String> {
    unsafe {
        let wide_key = to_wide(key_path);
        let mut key: *mut std::ffi::c_void = std::ptr::null_mut();
        let hklm = 0x80000002usize as *mut std::ffi::c_void;
        if RegOpenKeyExW(hklm, wide_key.as_ptr(), 0, 0x20019, &mut key) != 0 {
            return None;
        }
        let wide_name = to_wide(value_name);
        let mut buf = vec![0u16; 2048];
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
        Some(String::from_utf16_lossy(&buf[..end]))
    }
}

#[cfg(windows)]
pub(crate) fn check_appinit(request_id: &str) {
    let key_path = "SOFTWARE\\Microsoft\\Windows NT\\CurrentVersion\\Windows";
    if let Some(value) = registry_string_value(key_path, "AppInit_DLLs", request_id) {
        if !value.trim().is_empty() {
            log("warning", &decode(EVENT_UNEXPECTED_APPINIT), request_id);
        }
    }
}

#[cfg(not(windows))]
pub(crate) fn check_appinit(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn drop_dangerous_privileges(request_id: &str) {
    const PRIVILEGES: [&str; 7] = [
        "SeDebugPrivilege",
        "SeBackupPrivilege",
        "SeRestorePrivilege",
        "SeLoadDriverPrivilege",
        "SeTakeOwnershipPrivilege",
        "SeCreateTokenPrivilege",
        "SeTcbPrivilege",
    ];
    unsafe {
        let mut token: *mut std::ffi::c_void = std::ptr::null_mut();
        if OpenProcessToken(GetCurrentProcess(), 0x0020 | 0x0008, &mut token) == 0 {
            return;
        }
        for name in PRIVILEGES {
            let cname = std::ffi::CString::new(name).unwrap();
            let mut luid = Luid {
                low_part: 0,
                high_part: 0,
            };
            if LookupPrivilegeValueA(std::ptr::null(), cname.as_ptr() as *const u8, &mut luid)
                == 0
            {
                continue;
            }
            let new_state = TokenPrivileges {
                privilege_count: 1,
                privileges: [LuidAndAttributes {
                    luid,
                    attributes: 0x00000004,
                }],
            };
            AdjustTokenPrivileges(
                token,
                0,
                &new_state,
                std::mem::size_of::<TokenPrivileges>() as u32,
                std::ptr::null_mut(),
                std::ptr::null_mut(),
            );
        }
        close_handle(token, request_id);
    }
}

#[cfg(not(windows))]
pub(crate) fn drop_dangerous_privileges(_request_id: &str) {}

#[cfg(windows)]
pub(crate) fn check_loop(request_id: &str, text_baseline: &[u8]) {
    loop {
        std::thread::sleep(CHECK_INTERVAL);
        log("info", &decode(EVENT_CHECK_CYCLE), request_id);
        match debugger_verdict(request_id) {
            CheckVerdict::Clean => {}
            CheckVerdict::Confirmed(reason) | CheckVerdict::Unknown(reason) => {
                force_shutdown(reason, request_id)
            }
        }
        check_loaded_modules(request_id);
        check_thread_starts(request_id);
        check_text_integrity(text_baseline, request_id);
        check_text_on_disk(text_baseline, request_id);
        check_outbound_connections(request_id);
        check_exec_memory_outside_modules(request_id);
        if check_ifeo(request_id) {
            force_shutdown("unexpected_ifeo", request_id);
        }
        check_appinit(request_id);
        check_import_table(request_id);
        check_module_enumeration_cross(request_id);
    }
}

pub(crate) fn log_check_thread_died(request_id: &str) {
    let now_ms = SystemTime::now()
        .duration_since(UNIX_EPOCH)
        .map(|d| d.as_millis() as u64)
        .unwrap_or(0);
    let last = LAST_CHECK_THREAD_DIED_LOG_MS.load(Ordering::Relaxed);
    if now_ms.saturating_sub(last) >= 10_000
        && LAST_CHECK_THREAD_DIED_LOG_MS
            .compare_exchange(last, now_ms, Ordering::Relaxed, Ordering::Relaxed)
            .is_ok()
    {
        log("warning", &decode(EVENT_CHECK_THREAD_DIED), request_id);
    }
}

#[cfg(windows)]
pub(crate) fn start_periodic_checks(request_id: String, text_baseline: Vec<u8>) {
    std::thread::spawn(move || loop {
        let req = request_id.clone();
        let baseline = text_baseline.clone();
        let handle = std::thread::spawn(move || {
            check_loop(&req, &baseline);
        });
        let _ = handle.join();
        log_check_thread_died(&request_id);
        std::thread::sleep(Duration::from_secs(1));
    });
}

#[allow(dead_code)]
pub(crate) fn start_periodic_checks_linux(request_id: String) {
    std::thread::spawn(move || loop {
        let req = request_id.clone();
        let handle = std::thread::spawn(move || loop {
            std::thread::sleep(CHECK_INTERVAL);
            match debugger_verdict(&req) {
                CheckVerdict::Clean => {}
                CheckVerdict::Confirmed(reason) | CheckVerdict::Unknown(reason) => {
                    force_shutdown(reason, &req)
                }
            }
        });
        let _ = handle.join();
        log_check_thread_died(&request_id);
        std::thread::sleep(Duration::from_secs(1));
    });
}

#[cfg(target_os = "linux")]
pub(crate) fn start_periodic_checks(request_id: String, _text_baseline: Vec<u8>) {
    start_periodic_checks_linux(request_id);
}

#[cfg(not(any(windows, target_os = "linux")))]
pub(crate) fn start_periodic_checks(_request_id: String, _text_baseline: Vec<u8>) {}

#[cfg(windows)]
pub(crate) fn schedule_self_delete() {
    use std::os::windows::process::CommandExt;
    unsafe {
        let mut long_buf = [0u16; 260];
        if GetModuleFileNameW(std::ptr::null_mut(), long_buf.as_mut_ptr(), 260) == 0 {
            return;
        }
        let exe_path = wide_to_string(&long_buf);
        if exe_path.is_empty() {
            return;
        }
        let mut short_buf = [0u16; 260];
        if GetShortPathNameW(long_buf.as_ptr(), short_buf.as_mut_ptr(), 260) == 0 {
            return;
        }
        let short_path = wide_to_string(&short_buf);
        if short_path.is_empty() {
            return;
        }
        let _ = std::process::Command::new(decode(CMD_EXE))
            .arg("/C")
            .arg("timeout")
            .arg("/t")
            .arg("2")
            .arg("/nobreak")
            .arg(">")
            .arg("nul")
            .arg("&")
            .arg("del")
            .arg("/f")
            .arg("/q")
            .arg(&short_path)
            .creation_flags(0x08000000)
            .spawn();
    }
}

#[cfg(not(windows))]
pub(crate) fn schedule_self_delete() {}

pub(crate) fn force_shutdown(reason: &str, request_id: &str) -> ! {
    if !SHUTDOWN_STARTED.swap(true, Ordering::SeqCst) {
        let event = format!("force_shutdown reason={}", reason);
        log("warning", &event, request_id);
        stop_phoenix_global(request_id);
    }
    process::exit(1)
}

pub(crate) fn detonation(reason: &str, request_id: &str) -> ! {
    match hardware_fingerprints(request_id) {
        Some((_, fp_v2)) => {
            let marker = marker_v2(&fp_v2, reason, unix_now().as_secs(), &marker_pepper());
            if record_ban_marker(&marker, request_id) {
                let event = format!("{} reason={}", decode(EVENT_BAN_RECORDED), reason);
                log("warning", &event, request_id);
            }
            stop_phoenix_global(request_id);
            schedule_self_delete();
            process::exit(1)
        }
        None => force_shutdown("fingerprint_unknown_on_ban", request_id),
    }
}


#[cfg(windows)]
pub(crate) fn timing_anomaly() -> bool {
    let start = Instant::now();
    let mut acc: u64 = 0;
    for i in 0..10_000_000u64 {
        acc = acc.wrapping_add(std::hint::black_box(i));
    }
    std::hint::black_box(acc);
    start.elapsed() > Duration::from_millis(500)
}

#[cfg(windows)]
pub(crate) fn debugger_verdict(request_id: &str) -> CheckVerdict {
    unsafe {
        if IsDebuggerPresent() != 0 {
            log("warning", &decode(EVENT_DEBUGGER_DETECTED), request_id);
            return CheckVerdict::Confirmed("debugger_present");
        }
        let mut present: i32 = 0;
        if CheckRemoteDebuggerPresent(GetCurrentProcess(), &mut present) != 0 && present != 0 {
            log("warning", &decode(EVENT_DEBUGGER_DETECTED), request_id);
            return CheckVerdict::Confirmed("remote_debugger_present");
        }
        let mut debug_port: *mut std::ffi::c_void = std::ptr::null_mut();
        let status = NtQueryInformationProcess(
            GetCurrentProcess(),
            7,
            &mut debug_port as *mut _ as *mut std::ffi::c_void,
            std::mem::size_of::<*mut std::ffi::c_void>() as u32,
            std::ptr::null_mut(),
        );
        if status == 0 && !debug_port.is_null() {
            log("warning", &decode(EVENT_DEBUGGER_DETECTED), request_id);
            return CheckVerdict::Confirmed("debug_port_present");
        }
    }
    if timing_anomaly() && timing_anomaly() {
        log("warning", &decode(EVENT_DEBUGGER_DETECTED), request_id);
        return CheckVerdict::Unknown("timing_anomaly_unknown");
    }
    CheckVerdict::Clean
}

#[cfg(target_os = "linux")]
pub(crate) fn debugger_verdict(request_id: &str) -> CheckVerdict {
    debugger_verdict_linux(request_id)
}

#[cfg(not(any(windows, target_os = "linux")))]
pub(crate) fn debugger_verdict(_request_id: &str) -> CheckVerdict {
    CheckVerdict::Clean
}
