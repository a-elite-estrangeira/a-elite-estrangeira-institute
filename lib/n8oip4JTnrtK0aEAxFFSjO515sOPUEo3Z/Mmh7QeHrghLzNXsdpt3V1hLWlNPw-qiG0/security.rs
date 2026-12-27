use std::collections::HashSet;
use std::io::Write;
use std::path::PathBuf;
use std::process;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, Instant, SystemTime, UNIX_EPOCH};
use crate::shell::util::{log, unix_now};
use crate::shell::phoenix_process::stop_phoenix_global;
use crate::shell::classification::*;
use crate::shell::constants::*;
use crate::shell::crypto::{ct_eq, fingerprint_v1_from_parts, fingerprint_v2_from_parts};
#[cfg(windows)]
use crate::shell::win32::*;

pub(crate) static SHUTDOWN_STARTED: AtomicBool = AtomicBool::new(false);

#[cfg(windows)]
pub(crate) static TEXT_DISK_UNREADABLE_LOGGED: AtomicBool = AtomicBool::new(false);

pub(crate) static LAST_CHECK_THREAD_DIED_LOG_MS: AtomicU64 = AtomicU64::new(0);

#[cfg(windows)]
pub(crate) fn wide_to_string(buf: &[u16]) -> String {
    let end = buf.iter().position(|&c| c == 0).unwrap_or(buf.len());
    String::from_utf16_lossy(&buf[..end])
}

#[cfg(windows)]
pub(crate) fn to_wide(text: &str) -> Vec<u16> {
    text.encode_utf16().chain(std::iter::once(0)).collect()
}

#[cfg(windows)]
pub(crate) fn random_128_hex() -> Option<String> {
    unsafe {
        let mut buf = [0u8; 16];
        if BCryptGenRandom(std::ptr::null_mut(), buf.as_mut_ptr(), 16, 0x00000002) != 0 {
            return None;
        }
        Some(buf.iter().map(|b| format!("{:02x}", b)).collect())
    }
}

#[cfg(windows)]
pub(crate) fn sha256_hex(data: &[u8]) -> Option<String> {
    unsafe {
        let mut alg: *mut std::ffi::c_void = std::ptr::null_mut();
        let alg_id = to_wide("SHA256");
        if BCryptOpenAlgorithmProvider(
            &mut alg,
            alg_id.as_ptr(),
            std::ptr::null_mut(),
            0,
        ) != 0
        {
            return None;
        }
        let mut hash: *mut std::ffi::c_void = std::ptr::null_mut();
        if BCryptCreateHash(
            alg,
            &mut hash,
            std::ptr::null_mut(),
            0,
            std::ptr::null_mut(),
            0,
            0,
        ) != 0
        {
            BCryptCloseAlgorithmProvider(alg, 0);
            return None;
        }
        let mut ok = BCryptHashData(hash, data.as_ptr() as *mut u8, data.len() as u32, 0) == 0;
        let mut out = [0u8; 32];
        if ok {
            ok = BCryptFinishHash(hash, out.as_mut_ptr(), 32, 0) == 0;
        }
        BCryptDestroyHash(hash);
        BCryptCloseAlgorithmProvider(alg, 0);
        if ok {
            Some(out.iter().map(|b| format!("{:02x}", b)).collect())
        } else {
            None
        }
    }
}

#[cfg(windows)]
pub(crate) fn smbios_string(table: &[u8], index: usize) -> Option<String> {
    let mut pos = 0usize;
    let mut current = 1usize;
    while pos < table.len() {
        let end = table[pos..].iter().position(|&c| c == 0)?;
        if end == 0 {
            return None;
        }
        if current == index {
            let s = String::from_utf8_lossy(&table[pos..pos + end])
                .trim()
                .to_string();
            if s.is_empty() || s == "To be filled by O.E.M." {
                return None;
            }
            return Some(s);
        }
        current += 1;
        pos += end + 1;
    }
    None
}

#[cfg(windows)]
pub(crate) fn smbios_values() -> Vec<String> {
    let mut values = Vec::new();
    unsafe {
        let signature = u32::from_le_bytes(*b"RSMB");
        let needed = GetSystemFirmwareTable(signature, 0, std::ptr::null_mut(), 0);
        if needed == 0 || needed > 1024 * 1024 {
            return values;
        }
        let mut buf = vec![0u8; needed as usize];
        let got = GetSystemFirmwareTable(
            signature,
            0,
            buf.as_mut_ptr() as *mut std::ffi::c_void,
            needed,
        );
        if got == 0 || got as usize > buf.len() {
            return values;
        }
        let table = &buf[..got as usize];
        let mut off = 0usize;
        while off + 4 <= table.len() {
            let ty = table[off];
            let len = table[off + 1] as usize;
            if len < 4 || off + len > table.len() {
                break;
            }
            if ty == 1 && len >= 24 {
                let uuid = &table[off + 8..off + 24];
                if uuid.iter().any(|&b| b != 0) && uuid.iter().any(|&b| b != 0xFF) {
                    values.push(uuid.iter().map(|b| format!("{:02x}", b)).collect());
                }
            } else if ty == 2 && len >= 9 {
                let idx = table[off + 8] as usize;
                if idx > 0 {
                    if let Some(s) = smbios_string(&table[off + len..], idx) {
                        values.push(s);
                    }
                }
            }
            let mut end = off + len;
            loop {
                if end >= table.len() {
                    break;
                }
                let nul = match table[end..].iter().position(|&c| c == 0) {
                    Some(p) => end + p,
                    None => {
                        end = table.len();
                        break;
                    }
                };
                end = nul + 1;
                if end >= table.len() || table[end] == 0 {
                    end += 1;
                    break;
                }
            }
            if end > table.len() {
                end = table.len();
            }
            if end <= off {
                break;
            }
            off = end;
        }
    }
    values
}

#[cfg(windows)]
pub(crate) fn disk_serial() -> Option<String> {
    unsafe {
        let mut wbuf = [0u16; 260];
        if GetWindowsDirectoryW(wbuf.as_mut_ptr(), 260) == 0 {
            return None;
        }
        let win_dir = wide_to_string(&wbuf);
        let drive = win_dir.get(..2)?;
        let device_path = format!("\\\\.\\{}", drive);
        let wide_path = to_wide(&device_path);
        let handle = CreateFileW(
            wide_path.as_ptr(),
            0x80000000,
            0x00000001 | 0x00000002,
            std::ptr::null_mut(),
            3,
            0,
            std::ptr::null_mut(),
        );
        if handle.is_null() || handle as isize == -1 {
            return None;
        }
        let query = StoragePropertyQuery {
            property_id: 0,
            query_type: 0,
            additional_parameters: [0],
        };
        let mut out = vec![0u8; 1024];
        let mut returned: u32 = 0;
        let ok = DeviceIoControl(
            handle,
            0x2D1400,
            &query as *const StoragePropertyQuery as *const std::ffi::c_void,
            std::mem::size_of::<StoragePropertyQuery>() as u32,
            out.as_mut_ptr() as *mut std::ffi::c_void,
            out.len() as u32,
            &mut returned,
            std::ptr::null_mut(),
        ) != 0;
        CloseHandle(handle);
        if !ok || returned < 36 {
            return None;
        }
        let serial_off = u32::from_le_bytes(out[24..28].try_into().ok()?) as usize;
        if serial_off == 0 || serial_off >= returned as usize {
            return None;
        }
        let rest = &out[serial_off..returned as usize];
        let end = rest.iter().position(|&c| c == 0).unwrap_or(rest.len());
        let s = String::from_utf8_lossy(&rest[..end]).trim().to_string();
        if s.is_empty() {
            None
        } else {
            Some(s)
        }
    }
}

#[cfg(windows)]
pub(crate) fn mac_addresses() -> Vec<String> {
    let mut macs = Vec::new();
    unsafe {
        let mut size: u32 = 0;
        let ret = GetAdaptersAddresses(
            0,
            0,
            std::ptr::null_mut(),
            std::ptr::null_mut(),
            &mut size,
        );
        if ret != 111 || size == 0 {
            return macs;
        }
        let mut buf = vec![0u8; size as usize];
        let ret = GetAdaptersAddresses(
            0,
            0,
            std::ptr::null_mut(),
            buf.as_mut_ptr() as *mut std::ffi::c_void,
            &mut size,
        );
        if ret != 0 {
            return macs;
        }
        let base = buf.as_ptr() as usize;
        let mut off: usize = 0;
        while off + 96 <= buf.len() {
            let next = usize::from_le_bytes(buf[off + 8..off + 16].try_into().unwrap_or([0; 8]));
            let phys_len =
                u32::from_le_bytes(buf[off + 88..off + 92].try_into().unwrap_or([0; 4])) as usize;
            if phys_len == 6 {
                let bytes = &buf[off + 80..off + 86];
                if bytes.iter().any(|&b| b != 0) {
                    macs.push(
                        bytes
                            .iter()
                            .map(|b| format!("{:02x}", b))
                            .collect::<Vec<_>>()
                            .join(":"),
                    );
                }
            }
            if next == 0 {
                break;
            }
            if next < base {
                break;
            }
            let next_off = next - base;
            if next_off <= off || next_off >= buf.len() {
                break;
            }
            off = next_off;
        }
    }
    macs.sort();
    macs.dedup();
    macs
}


// Anti-VM collector (Windows). Reads SMBIOS Type 0/1/2 identity fields
// through a separate parse: smbios_values and the hardware fingerprint
// parts are untouched, so fingerprints do not rotate. Guest registry
// services/keys, adapter MACs and the CPUID hypervisor vendor feed the
// pure classify_vm policy above. Raw field values are never logged.
#[cfg(windows)]
pub(crate) fn smbios_guest_fields() -> Vec<String> {
    let mut fields = Vec::new();
    unsafe {
        let signature = u32::from_le_bytes(*b"RSMB");
        let needed = GetSystemFirmwareTable(signature, 0, std::ptr::null_mut(), 0);
        if needed == 0 || needed > 1024 * 1024 {
            return fields;
        }
        let mut buf = vec![0u8; needed as usize];
        let got = GetSystemFirmwareTable(
            signature,
            0,
            buf.as_mut_ptr() as *mut std::ffi::c_void,
            needed,
        );
        if got == 0 || got as usize > buf.len() {
            return fields;
        }
        let raw = &buf[..got as usize];
        // RawSMBIOSData: 4 version bytes, u32 table length, then the
        // structure table itself.
        if raw.len() < 8 {
            return fields;
        }
        let declared = u32::from_le_bytes([raw[4], raw[5], raw[6], raw[7]]) as usize;
        if declared == 0 || 8 + declared > raw.len() {
            return fields;
        }
        let table = &raw[8..8 + declared];
        let mut off = 0usize;
        while off + 4 <= table.len() {
            let ty = table[off];
            let len = table[off + 1] as usize;
            if len < 4 || off + len > table.len() {
                break;
            }
            // Type 0 BIOS vendor/version, Type 1 system
            // manufacturer/product/version/serial, Type 2 baseboard
            // manufacturer/product/version: string-index offsets.
            let offsets: &[usize] = match ty {
                0 => &[4, 5],
                1 => &[4, 5, 6, 7],
                2 => &[4, 5, 6],
                _ => &[],
            };
            for &offset in offsets {
                if offset < len {
                    let idx = table[off + offset] as usize;
                    if idx > 0 {
                        if let Some(s) = smbios_string(&table[off + len..], idx) {
                            fields.push(s);
                        }
                    }
                }
            }
            let mut end = off + len;
            loop {
                if end >= table.len() {
                    break;
                }
                let nul = match table[end..].iter().position(|&c| c == 0) {
                    Some(p) => end + p,
                    None => {
                        end = table.len();
                        break;
                    }
                };
                end = nul + 1;
                if end >= table.len() || table[end] == 0 {
                    end += 1;
                    break;
                }
            }
            if end > table.len() {
                end = table.len();
            }
            if end <= off {
                break;
            }
            off = end;
        }
    }
    fields
}

#[cfg(all(windows, target_arch = "x86_64"))]
pub(crate) fn cpuid_hypervisor_vendor() -> Option<String> {
    use std::arch::x86_64::__cpuid;
    // Leaf 1 ECX bit 31: hypervisor present. Leaf 0x40000000 then
    // carries the 12-byte vendor signature in EBX, ECX, EDX order.
    let leaf1 = __cpuid(1);
    if leaf1.ecx & (1 << 31) == 0 {
        return None;
    }
    let hypervisor = __cpuid(0x4000_0000);
    if hypervisor.eax < 0x4000_0000 {
        return None;
    }
    let mut bytes = [0u8; 12];
    bytes[0..4].copy_from_slice(&hypervisor.ebx.to_le_bytes());
    bytes[4..8].copy_from_slice(&hypervisor.ecx.to_le_bytes());
    bytes[8..12].copy_from_slice(&hypervisor.edx.to_le_bytes());
    let vendor = String::from_utf8_lossy(&bytes).trim().to_string();
    if vendor.is_empty() {
        None
    } else {
        Some(vendor)
    }
}

#[cfg(all(windows, not(target_arch = "x86_64")))]
pub(crate) fn cpuid_hypervisor_vendor() -> Option<String> {
    None
}

#[cfg(windows)]
pub(crate) fn virtual_machine_verdict(request_id: &str) -> CheckVerdict {
    // Guest-only registry services and keys. No vmic* Hyper-V host
    // services and no vmci (VMware host) entries: see classify_vm.
    const GUEST_REGISTRY_KEYS: [&str; 18] = [
        "SOFTWARE\\Oracle\\VirtualBox Guest Additions",
        "SYSTEM\\CurrentControlSet\\Services\\VBoxGuest",
        "SYSTEM\\CurrentControlSet\\Services\\VBoxService",
        "SYSTEM\\CurrentControlSet\\Services\\VBoxSF",
        "SOFTWARE\\VMware, Inc.\\VMware Tools",
        "SYSTEM\\CurrentControlSet\\Services\\VMTools",
        "SYSTEM\\CurrentControlSet\\Services\\vmhgfs",
        "SYSTEM\\CurrentControlSet\\Services\\vmmemctl",
        "SYSTEM\\CurrentControlSet\\Services\\qemu-ga",
        "SOFTWARE\\Parallels\\Parallels Tools",
        "SYSTEM\\CurrentControlSet\\Services\\prl_tg",
        "SYSTEM\\CurrentControlSet\\Services\\prl_fs",
        "SYSTEM\\CurrentControlSet\\Services\\xenbus",
        "SYSTEM\\CurrentControlSet\\Services\\xennet",
        "SYSTEM\\CurrentControlSet\\Services\\xenvbd",
        "SOFTWARE\\Citrix\\XenTools",
        "SOFTWARE\\Microsoft\\Virtual Machine\\Guest\\Parameters",
        "SYSTEM\\CurrentControlSet\\Services\\VBoxMouse",
    ];
    let signals = VmSignals {
        smbios_fields: smbios_guest_fields(),
        registry_guest_hits: GUEST_REGISTRY_KEYS
            .iter()
            .filter(|key| registry_key_exists(key, request_id))
            .map(|key| key.to_string())
            .collect(),
        mac_addresses: mac_addresses(),
        cpuid_hypervisor_vendor: cpuid_hypervisor_vendor(),
    };
    let assessment = classify_vm(&signals);
    let event = format!(
        "virtual_machine_gate exact={} strong={} cpuid={} mac_weak={}",
        assessment.smbios_exact,
        assessment.strong_families,
        assessment.cpuid_corroborating,
        assessment.mac_weak
    );
    log("info", &event, request_id);
    assessment.verdict
}

#[cfg(not(windows))]
pub(crate) fn virtual_machine_verdict(_request_id: &str) -> CheckVerdict {
    CheckVerdict::Clean
}

#[cfg(windows)]
pub(crate) fn machine_guid(request_id: &str) -> Option<String> {
    registry_string_value(
        &decode(MACHINE_GUID_KEY),
        &decode(MACHINE_GUID_VALUE),
        request_id,
    )
}

#[cfg(windows)]
pub(crate) fn hardware_parts(request_id: &str) -> Vec<String> {
    let mut parts: Vec<String> = Vec::new();
    parts.extend(smbios_values());
    if let Some(serial) = disk_serial() {
        parts.push(serial);
    }
    parts.extend(mac_addresses());
    if let Some(guid) = machine_guid(request_id) {
        if !guid.trim().is_empty() {
            parts.push(guid);
        }
    }
    parts.sort();
    parts.dedup();
    parts
}

// Dual-check: v1 legacy digest (migration only) and v2 salted/peppered HMAC.
// None means Unknown: caller must fail closed without a permanent ban.
#[cfg(windows)]
pub(crate) fn hardware_fingerprints(request_id: &str) -> Option<(String, String)> {
    let parts = hardware_parts(request_id);
    if parts.is_empty() {
        return None;
    }
    let v1 = sha256_hex(parts.join("|").as_bytes())?;
    debug_assert_eq!(v1, fingerprint_v1_from_parts(&parts));
    let v2 = fingerprint_v2_from_parts(&parts, &env_or_empty("ELITE_FINGERPRINT_PEPPER"));
    Some((v1, v2))
}

#[cfg(unix)]
pub(crate) fn hardware_fingerprints(request_id: &str) -> Option<(String, String)> {
    hardware_fingerprints_unix(request_id)
}

#[cfg(not(any(windows, unix)))]
pub(crate) fn hardware_fingerprints(_request_id: &str) -> Option<(String, String)> {
    None
}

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
            // Unknown: cannot prove integrity. Fail closed, no permanent ban.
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
                    // Unknown (JIT/AV can look like this): shutdown, no ban.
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


// ---- Ban marker file (unix): 0600, temp file + rename in the same dir ----
// Helpers are compiled everywhere so tests exercise them on Windows too;
// the mode bits only exist on unix. A present but unreadable, oversized or
// non-UTF8 marker reads back as an invalid sentinel, never as "no marker",
// so the startup gate fails closed instead of unbanning by corruption.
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
    let pepper = env_or_empty("ELITE_MARKER_PEPPER");
    if pepper.is_empty() {
        env_or_empty("ELITE_FINGERPRINT_PEPPER")
    } else {
        pepper
    }
}

pub(crate) fn recovery_accepted(fp_v2: &str) -> bool {
    recovery_token_valid(
        &env_or_empty("ELITE_RECOVERY_TOKEN"),
        &env_or_empty("ELITE_RECOVERY_SECRET"),
        fp_v2,
        unix_now().as_secs(),
    )
}

// Startup gate. Dual-check v1 (legacy plain digest) and v2 (HMAC marker).
// Unknown fingerprint or invalid marker fails closed with a shutdown and no
// new permanent ban; a valid offline recovery token clears the marker.
// One implementation for every platform: only the marker storage
// (registry on Windows, 0600 file on unix) and the fingerprint source
// differ behind record/read/delete_ban_marker and hardware_fingerprints.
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
            // Migrate legacy marker to v2 with reason and timestamp.
            let migrated = marker_v2(&fp_v2, "legacy_migration", unix_now().as_secs(), &pepper);
            let _ = record_ban_marker(&migrated, request_id);
        }
        let event = format!("{} fp_v2={}", decode(EVENT_HARDWARE_BANNED), fp_v2);
        log("warning", &event, request_id);
        return true;
    }
    if v2.is_some() {
        // Valid marker for different hardware: not this machine.
        log("warning", "ban_marker_other_hardware", request_id);
        return false;
    }
    if recovery_accepted(&fp_v2) && delete_ban_marker(request_id) {
        log("warning", "ban_marker_recovered", request_id);
        return false;
    }
    force_shutdown("ban_marker_invalid_unknown", request_id)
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

// Linux periodic trigger: TracerPid is re-checked on the same interval
// and with the same supervisor shape as the Windows check loop. A tracer
// is Confirmed, an unreadable status is Unknown; both shut down and
// neither writes a permanent ban (parity with the Windows debugger gate).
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

// Unix never self-deletes: the ban marker plus exit is the whole
// enforcement there. Only the Windows build schedules its own removal.
#[cfg(not(windows))]
pub(crate) fn schedule_self_delete() {}

// Idempotent forced shutdown: first caller stops Phoenix, later callers only
// exit. Never writes a ban marker and never self-deletes.
pub(crate) fn force_shutdown(reason: &str, request_id: &str) -> ! {
    if !SHUTDOWN_STARTED.swap(true, Ordering::SeqCst) {
        let event = format!("force_shutdown reason={}", reason);
        log("warning", &event, request_id);
        stop_phoenix_global(request_id);
    }
    process::exit(1)
}

// Confirmed tamper only. Unknown fingerprint degrades to shutdown, no ban.
// One implementation for every platform; schedule_self_delete is a no-op
// off Windows, so unix enforcement is marker + Phoenix stop + exit only.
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
    // Timing alone is not proof (load/AV spikes): Unknown only when the
    // anomaly repeats on an immediate retest. Shutdown, never a ban.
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
