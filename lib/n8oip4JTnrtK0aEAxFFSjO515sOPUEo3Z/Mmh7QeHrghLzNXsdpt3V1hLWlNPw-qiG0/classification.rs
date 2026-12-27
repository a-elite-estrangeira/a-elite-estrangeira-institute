use std::process::{Command, Stdio};
use crate::shell::util::log;
use crate::shell::constants::*;
use crate::shell::crypto::{ct_eq, fingerprint_v1_from_parts, fingerprint_v2_from_parts, hmac_sha256_hex};

// ---- Defensive layer: verdicts, fingerprint v2, marker v2, recovery, IPC ----
// Unknown means the check could not prove Clean or Confirmed. Unknown fails
// closed with a shutdown and never writes a permanent ban marker.
#[derive(Clone, Copy, PartialEq, Eq, Debug)]
pub(crate) enum CheckVerdict {
    Clean,
    Unknown(&'static str),
    Confirmed(&'static str),
}

// ---- Anti-VM gate: pure classifier over collected guest signals ----
// Policy: block only on an exact SMBIOS guest identity, on two strong
// families (SMBIOS guest marker + guest registry), or on one strong
// family corroborated by a known non-Microsoft hypervisor CPUID vendor.
// MAC OUI is weak evidence only and never decides. The Microsoft Hv
// CPUID vendor, the Hyper-V MAC OUI and vmic* services also appear on
// a Hyper-V / VBS / WSL host, so they never block by themselves or
// together. No evidence is Clean: this gate never returns Unknown and
// the caller only force_shutdowns, never calls detonation, so a virtual
// machine is refused for the session without a permanent ban marker.
#[derive(Clone, Debug, Default, PartialEq, Eq)]
pub(crate) struct VmSignals {
    pub(crate) smbios_fields: Vec<String>,
    pub(crate) registry_guest_hits: Vec<String>,
    pub(crate) mac_addresses: Vec<String>,
    pub(crate) cpuid_hypervisor_vendor: Option<String>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub(crate) struct VmAssessment {
    pub(crate) verdict: CheckVerdict,
    pub(crate) smbios_exact: bool,
    pub(crate) strong_families: usize,
    pub(crate) cpuid_corroborating: bool,
    pub(crate) mac_weak: bool,
}

pub(crate) fn vm_normalize(value: &str) -> String {
    value.trim().to_ascii_lowercase()
}

pub(crate) fn vm_smbios_exact(fields: &[String]) -> bool {
    let has = |needle: &str| fields.iter().any(|field| field.contains(needle));
    // Unique guest identities: VirtualBox, VMware, QEMU, Parallels, Xen.
    if has("virtualbox")
        || has("innotek")
        || has("vmware")
        || has("parallels")
        || has("bochs")
        || has("qemu")
        || has("standard pc (i440fx")
        || has("standard pc (q35")
        || has("hvm domu")
        || fields.iter().any(|field| field == "xen")
    {
        return true;
    }
    // Hyper-V guest: the Microsoft manufacturer alone also ships on
    // bare-metal Surface hardware; only the exact pair is a guest.
    has("microsoft") && fields.iter().any(|field| field == "virtual machine")
}

pub(crate) fn vm_smbios_strong(fields: &[String]) -> bool {
    let has = |needle: &str| fields.iter().any(|field| field.contains(needle));
    vm_smbios_exact(fields)
        || has("virtual machine")
        || has("virtual platform")
        || has("virtual pc")
        || has("hyper-v")
        || has("kvm")
        || has("bhyve")
}

pub(crate) fn vm_registry_strong(hits: &[String]) -> bool {
    // Guest-only services and keys. Host-ambiguous entries are absent
    // on purpose: vmic* integration services run on a Hyper-V host and
    // vmci ships with VMware host products, so neither counts here.
    const GUEST_MARKERS: [&str; 17] = [
        "virtualbox guest",
        "vboxguest",
        "vboxservice",
        "vboxsf",
        "vmware tools",
        "vmtools",
        "vmhgfs",
        "vmmemctl",
        "qemu-ga",
        "qemu guest",
        "parallels tools",
        "prl_tg",
        "prl_fs",
        "xenbus",
        "xennet",
        "xenvbd",
        "virtual machine/guest",
    ];
    hits.iter().any(|hit| {
        let normalized = vm_normalize(hit).replace('\\', "/");
        GUEST_MARKERS
            .iter()
            .any(|marker| normalized.contains(marker))
    })
}

pub(crate) fn vm_cpuid_corroborating(vendor: Option<&str>) -> bool {
    // Corroborating only, never sufficient alone. "microsoft hv" is
    // excluded: a Hyper-V / VBS / WSL host presents it on bare metal.
    matches!(
        vendor.map(vm_normalize).as_deref(),
        Some(
            "vmwarevmware"
                | "vboxvboxvbox"
                | "kvmkvmkvm"
                | "xenvmmxenvmm"
                | "prl hyperv"
                | "tcgtcgtcgtcg"
                | "bhyve bhyve"
        )
    )
}

pub(crate) fn vm_mac_weak(mac_addresses: &[String]) -> bool {
    // Weak only: host virtual adapters (Hyper-V vEthernet, VMware and
    // VirtualBox host networking) carry the same OUIs as guests.
    const GUEST_OUIS: [&str; 8] = [
        "000c29", "005056", "000569", // VMware
        "080027", // VirtualBox
        "525400", // QEMU/KVM
        "001c42", // Parallels
        "00163e", // Xen
        "00155d", // Hyper-V (also host vEthernet)
    ];
    mac_addresses.iter().any(|mac| {
        let compact: String = mac
            .chars()
            .filter(|c| c.is_ascii_alphanumeric())
            .collect::<String>()
            .to_ascii_lowercase();
        GUEST_OUIS.iter().any(|oui| compact.starts_with(oui))
    })
}

pub(crate) fn classify_vm(signals: &VmSignals) -> VmAssessment {
    let fields: Vec<String> = signals
        .smbios_fields
        .iter()
        .map(|field| vm_normalize(field))
        .filter(|field| !field.is_empty())
        .collect();
    let smbios_exact = vm_smbios_exact(&fields);
    let strong_families = usize::from(vm_smbios_strong(&fields))
        + usize::from(vm_registry_strong(&signals.registry_guest_hits));
    let cpuid_corroborating =
        vm_cpuid_corroborating(signals.cpuid_hypervisor_vendor.as_deref());
    let mac_weak = vm_mac_weak(&signals.mac_addresses);
    let confirmed = smbios_exact
        || strong_families >= 2
        || (strong_families == 1 && cpuid_corroborating);
    VmAssessment {
        verdict: if confirmed {
            CheckVerdict::Confirmed("virtual_machine_detected")
        } else {
            CheckVerdict::Clean
        },
        smbios_exact,
        strong_families,
        cpuid_corroborating,
        mac_weak,
    }
}

pub(crate) fn env_or_empty(name: &str) -> String {
    std::env::var(name).unwrap_or_default()
}

// ---- Non-Windows hardware identity: Linux machine-id/DMI, macOS ioreg ----
// Pure parsers and the *_unix helpers are compiled on every platform
// (allow(dead_code) where a platform never calls them) so the Windows test
// run type-checks and exercises them; only the cfg-selected wrappers run
// them in production. Raw identifiers never leave this process: parts are
// only fed into the v1/v2 digests above, never logged.
#[allow(dead_code)]
pub(crate) fn normalize_hw_part(value: &str) -> Option<String> {
    let value = value.trim().trim_matches('"').trim();
    if value.is_empty() || value.len() > 128 {
        return None;
    }
    // '|' is the part separator in the fingerprint input; whitespace or
    // control bytes mean the source was not a plain identifier.
    if !value.bytes().all(|b| b.is_ascii_graphic() && b != b'|') {
        return None;
    }
    let lower = value.to_ascii_lowercase();
    const PLACEHOLDERS: [&str; 12] = [
        "none",
        "unknown",
        "not specified",
        "not available",
        "to be filled by o.e.m.",
        "default string",
        "system serial number",
        "0123456789",
        "00000000-0000-0000-0000-000000000000",
        "ffffffff-ffff-ffff-ffff-ffffffffffff",
        "00000000",
        "ffffffff",
    ];
    if PLACEHOLDERS.contains(&lower.as_str()) || lower.bytes().all(|b| b == b'0') {
        return None;
    }
    Some(lower)
}

#[allow(dead_code)]
pub(crate) fn parse_machine_id(content: &str) -> Option<String> {
    let cleaned: String = content.trim().chars().filter(|c| *c != '-').collect();
    if cleaned.len() != 32
        || !cleaned.bytes().all(|b| b.is_ascii_hexdigit())
        || cleaned.bytes().all(|b| b == b'0')
    {
        return None;
    }
    Some(cleaned.to_ascii_lowercase())
}

#[allow(dead_code)]
pub(crate) fn parse_dmi_value(content: &str) -> Option<String> {
    normalize_hw_part(content)
}

#[allow(dead_code)]
pub(crate) fn parse_ioreg_value(output: &str, key: &str) -> Option<String> {
    let needle = format!("\"{}\"", key);
    for line in output.lines() {
        if !line.contains(&needle) {
            continue;
        }
        let (_, value) = line.split_once('=')?;
        return normalize_hw_part(value);
    }
    None
}

#[allow(dead_code)]
pub(crate) fn parse_tracer_pid(status: &str) -> Option<u32> {
    for line in status.lines() {
        if let Some(value) = line.strip_prefix("TracerPid:") {
            return value.trim().parse::<u32>().ok();
        }
    }
    None
}

#[allow(dead_code)]
pub(crate) fn tracer_pid_verdict(tracer_pid: Option<u32>) -> CheckVerdict {
    match tracer_pid {
        Some(0) => CheckVerdict::Clean,
        Some(_) => CheckVerdict::Confirmed("tracer_pid_present"),
        None => CheckVerdict::Unknown("tracer_pid_unknown"),
    }
}

#[allow(dead_code)]
pub(crate) fn hardware_parts_linux() -> Vec<String> {
    let mut parts: Vec<String> = Vec::new();
    for path in ["/etc/machine-id", "/var/lib/dbus/machine-id"] {
        if let Ok(content) = std::fs::read_to_string(path) {
            if let Some(id) = parse_machine_id(&content) {
                parts.push(format!("linux:machine-id:{}", id));
                break;
            }
        }
    }
    // product_uuid is often root-only; unreadable or placeholder DMI
    // values are skipped, never invented. Machine-id alone still yields
    // a fingerprint; no parts at all means Unknown (fail closed).
    for (label, path) in [
        ("product-uuid", "/sys/class/dmi/id/product_uuid"),
        ("product-serial", "/sys/class/dmi/id/product_serial"),
        ("board-serial", "/sys/class/dmi/id/board_serial"),
        ("chassis-serial", "/sys/class/dmi/id/chassis_serial"),
    ] {
        if let Ok(content) = std::fs::read_to_string(path) {
            if let Some(value) = parse_dmi_value(&content) {
                parts.push(format!("linux:dmi-{}:{}", label, value));
            }
        }
    }
    parts.sort();
    parts.dedup();
    parts
}

#[allow(dead_code)]
pub(crate) fn hardware_parts_macos() -> Vec<String> {
    let mut parts: Vec<String> = Vec::new();
    let output = Command::new("/usr/sbin/ioreg")
        .args(["-rd1", "-c", "IOPlatformExpertDevice"])
        .stdin(Stdio::null())
        .stderr(Stdio::null())
        .output();
    if let Ok(output) = output {
        if output.status.success() && output.stdout.len() <= 1_000_000 {
            let text = String::from_utf8_lossy(&output.stdout);
            if let Some(uuid) = parse_ioreg_value(&text, "IOPlatformUUID") {
                parts.push(format!("macos:ioplatform-uuid:{}", uuid));
            }
            if let Some(serial) = parse_ioreg_value(&text, "IOPlatformSerialNumber") {
                parts.push(format!("macos:ioplatform-serial:{}", serial));
            }
        }
    }
    parts.sort();
    parts.dedup();
    parts
}

#[allow(dead_code)]
pub(crate) fn hardware_parts_unix() -> Vec<String> {
    if cfg!(target_os = "linux") {
        hardware_parts_linux()
    } else if cfg!(target_os = "macos") {
        hardware_parts_macos()
    } else {
        Vec::new()
    }
}

// Same dual-check contract as Windows: v1 legacy digest, v2 peppered HMAC,
// None means Unknown and the caller fails closed without a permanent ban.
// The pure SHA-256 already in this file is used, so no new dependency is
// added and the Windows v2 output is untouched.
#[allow(dead_code)]
pub(crate) fn hardware_fingerprints_unix(_request_id: &str) -> Option<(String, String)> {
    let parts = hardware_parts_unix();
    if parts.is_empty() {
        return None;
    }
    let v1 = fingerprint_v1_from_parts(&parts);
    let v2 = fingerprint_v2_from_parts(&parts, &env_or_empty("ELITE_FINGERPRINT_PEPPER"));
    Some((v1, v2))
}

#[allow(dead_code)]
pub(crate) fn debugger_verdict_linux(request_id: &str) -> CheckVerdict {
    let tracer_pid = std::fs::read_to_string("/proc/self/status")
        .ok()
        .and_then(|status| parse_tracer_pid(&status));
    let verdict = tracer_pid_verdict(tracer_pid);
    if verdict != CheckVerdict::Clean {
        log("warning", &decode(EVENT_DEBUGGER_DETECTED), request_id);
    }
    verdict
}

// Marker v2: v2.<fp_v2>.<reason>.<unix_ts>.<hmac_hex>
pub(crate) fn marker_v2(fp_v2: &str, reason: &str, unix_ts: u64, pepper: &str) -> String {
    let key: &[u8] = if pepper.is_empty() {
        b"elite-marker-v2-salt"
    } else {
        pepper.as_bytes()
    };
    let mac = hmac_sha256_hex(
        key,
        format!("elite-marker-v2|{}|{}|{}", fp_v2, reason, unix_ts).as_bytes(),
    );
    format!("v2.{}.{}.{}.{}", fp_v2, reason, unix_ts, mac)
}

pub(crate) fn parse_marker_v2(marker: &str, pepper: &str) -> Option<(String, String, u64)> {
    let mut it = marker.split('.');
    if it.next()? != "v2" {
        return None;
    }
    let fp = it.next()?;
    let reason = it.next()?;
    let ts: u64 = it.next()?.parse().ok()?;
    let mac = it.next()?;
    if it.next().is_some()
        || fp.len() != 64
        || !fp.bytes().all(|b| b.is_ascii_hexdigit())
        || reason.is_empty()
        || !reason.bytes().all(|b| b.is_ascii_lowercase() || b == b'_')
    {
        return None;
    }
    let expected = marker_v2(fp, reason, ts, pepper);
    let expected_mac = expected.rsplit('.').next()?;
    if ct_eq(mac, expected_mac) {
        Some((fp.to_string(), reason.to_string(), ts))
    } else {
        None
    }
}

// Recovery token signed offline with ELITE_RECOVERY_SECRET (never in repo):
// v1.<expiry_unix>.<hmac(secret, "elite-recovery-v1|<fp_v2>|<expiry>")>
pub(crate) fn recovery_token_valid(token: &str, secret: &str, fp_v2: &str, now_unix: u64) -> bool {
    if secret.is_empty() || token.is_empty() {
        return false;
    }
    let mut it = token.split('.');
    if it.next() != Some("v1") {
        return false;
    }
    let Some(expiry) = it.next().and_then(|v| v.parse::<u64>().ok()) else {
        return false;
    };
    let Some(mac) = it.next() else { return false };
    if it.next().is_some() || expiry < now_unix || expiry > now_unix + 30 * 24 * 3600 {
        return false;
    }
    let expected = hmac_sha256_hex(
        secret.as_bytes(),
        format!("elite-recovery-v1|{}|{}", fp_v2, expiry).as_bytes(),
    );
    ct_eq(mac, &expected)
}
