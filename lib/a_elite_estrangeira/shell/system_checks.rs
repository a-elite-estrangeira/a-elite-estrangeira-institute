#[cfg(windows)]
use crate::shell::constants::*;
#[cfg(windows)]
use crate::shell::hardware_identity::to_wide;
#[cfg(windows)]
use crate::shell::module_checks::{close_handle, loaded_module_ranges};
#[cfg(windows)]
use crate::shell::security::force_shutdown;
#[cfg(windows)]
use crate::shell::shell_log::log;
#[cfg(windows)]
use crate::shell::win32::*;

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
