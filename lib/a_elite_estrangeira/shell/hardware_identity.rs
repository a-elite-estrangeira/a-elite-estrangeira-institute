use crate::shell::classification::*;
#[cfg(windows)]
use crate::shell::constants::*;
#[cfg(windows)]
use crate::shell::crypto::{fingerprint_v1_from_parts, fingerprint_v2_from_parts};
#[cfg(windows)]
use crate::shell::security::{registry_key_exists, registry_string_value};
#[cfg(windows)]
use crate::shell::shell_log::log;
#[cfg(windows)]
use crate::shell::win32::*;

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

#[cfg(windows)]
pub(crate) fn hardware_fingerprints(request_id: &str) -> Option<(String, String)> {
    let parts = hardware_parts(request_id);
    if parts.is_empty() {
        return None;
    }
    let v1 = sha256_hex(parts.join("|").as_bytes())?;
    debug_assert_eq!(v1, fingerprint_v1_from_parts(&parts));
    let v2 = fingerprint_v2_from_parts(&parts, &env_or_empty("FINGERPRINT_PEPPER"));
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
