use std::process;
use std::sync::Mutex;
use std::time::Instant;

use crate::shell::classification::{
    CheckVerdict, VmSignals, classify_vm, marker_v2, parse_dmi_value, parse_ioreg_value,
    parse_machine_id, parse_marker_v2, parse_tracer_pid, recovery_token_valid, tracer_pid_verdict,
};
use crate::shell::constants::{IPC_FAST_INTERVAL, decode};
use crate::shell::crypto::{
    fingerprint_v1_from_parts, fingerprint_v2_from_parts, hex_lower, hmac_sha256_hex, sha256_pure,
};
use crate::shell::ipc::{
    IPC_LOCAL_ORIGINS, ipc_muse_origin_allowed, ipc_origin_allowed, ipc_throttle_ok,
    parse_telegram_internal,
};
use crate::shell::scripts::ERROR_HTML;
use crate::shell::security::{delete_marker_file, read_marker_file, write_marker_file};
use crate::shell::util::unix_now;
use crate::shell::webviews::{BROWSER_ARGS, TELEGRAM_URL, telegram_navigation_allowed};

#[test]
fn sha256_known_vectors() {
    assert_eq!(
        hex_lower(&sha256_pure(b"")),
        "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855"
    );
    assert_eq!(
        hex_lower(&sha256_pure(b"abc")),
        "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    );
}

#[test]
fn hmac_rfc4231_vector() {
    assert_eq!(
        hmac_sha256_hex(&[0x0b; 20], b"Hi There"),
        "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7"
    );
}

#[test]
fn fingerprint_v2_differs_from_v1_and_pepper_rotates() {
    let parts = vec!["a".to_string(), "b".to_string()];
    let v1 = fingerprint_v1_from_parts(&parts);
    let v2 = fingerprint_v2_from_parts(&parts, "");
    let v2_peppered = fingerprint_v2_from_parts(&parts, "pepper-one");
    assert_ne!(v1, v2);
    assert_ne!(v2, v2_peppered);
    assert_eq!(v2, fingerprint_v2_from_parts(&parts, ""));
}

#[test]
fn marker_v2_roundtrip_and_tamper_rejected() {
    let fp = "a".repeat(64);
    let marker = marker_v2(&fp, "text_section_modified", 1_700_000_000, "pepper");
    let parsed = parse_marker_v2(&marker, "pepper").expect("valid marker");
    assert_eq!(parsed.0, fp);
    assert_eq!(parsed.1, "text_section_modified");
    assert_eq!(parsed.2, 1_700_000_000);
    assert!(parse_marker_v2(&marker, "wrong-pepper").is_none());
    let tampered = marker.replace("text_section_modified", "legacy_migration");
    assert!(parse_marker_v2(&tampered, "pepper").is_none());
    assert!(parse_marker_v2(&fp, "pepper").is_none());
}

#[test]
fn recovery_token_expiry_and_signature() {
    let fp = "b".repeat(64);
    let expiry = 1_700_003_600u64;
    let mac = hmac_sha256_hex(
        b"offline-secret",
        format!("elite-recovery-v1|{}|{}", fp, expiry).as_bytes(),
    );
    let token = format!("v1.{}.{}", expiry, mac);
    assert!(recovery_token_valid(&token, "offline-secret", &fp, 1_700_000_000));
    assert!(!recovery_token_valid(&token, "offline-secret", &fp, expiry + 1));
    assert!(!recovery_token_valid(&token, "wrong-secret", &fp, 1_700_000_000));
    assert!(!recovery_token_valid(&token, "", &fp, 1_700_000_000));
    assert!(!recovery_token_valid("", "offline-secret", &fp, 1_700_000_000));
}

#[test]
fn ipc_origin_scheme_host_port_exact() {
    assert!(ipc_origin_allowed("https://localhost:666/", IPC_LOCAL_ORIGINS));
    assert!(ipc_origin_allowed("https://127.0.0.1:666/x?y=1", IPC_LOCAL_ORIGINS));
    assert!(!ipc_origin_allowed("http://localhost:666/", IPC_LOCAL_ORIGINS));
    assert!(!ipc_origin_allowed("https://localhost:667/", IPC_LOCAL_ORIGINS));
    assert!(!ipc_origin_allowed("https://localhost/", IPC_LOCAL_ORIGINS));
    assert!(!ipc_origin_allowed("https://evil-localhost:666/", IPC_LOCAL_ORIGINS));
    assert!(!ipc_origin_allowed("https://localhost@evil.example:666/", IPC_LOCAL_ORIGINS));
    assert!(!ipc_origin_allowed("about:blank", IPC_LOCAL_ORIGINS));
    assert!(ipc_muse_origin_allowed("https://muse.ai/chat"));
    assert!(ipc_muse_origin_allowed("https://www.muse.ai:443/"));
    assert!(!ipc_muse_origin_allowed("https://muse.ai:8443/"));
    assert!(!ipc_muse_origin_allowed("https://sub.muse.ai/"));
}

#[test]
fn ipc_throttle_blocks_burst() {
    let last = Mutex::new(Instant::now() - IPC_FAST_INTERVAL);
    assert!(ipc_throttle_ok(&last, IPC_FAST_INTERVAL));
    assert!(!ipc_throttle_ok(&last, IPC_FAST_INTERVAL));
}

#[test]
fn ipc_coalescing_is_per_type_and_final_show_hide_always_arrives() {
    use crate::shell::ipc::{LatestWins, Offer};
    use std::time::Duration;

    // One coalescer per message type: a muse_internal or overlay
    // burst in the same frame cannot consume or discard the final
    // telegram show/hide, and vice versa.
    let start = Instant::now();
    let mut telegram = LatestWins::new(IPC_FAST_INTERVAL);
    let mut internal = LatestWins::new(IPC_FAST_INTERVAL);
    let mut overlay = LatestWins::new(IPC_FAST_INTERVAL);

    assert!(matches!(telegram.offer(true, start), Offer::SendNow(true)));
    assert!(matches!(internal.offer(true, start), Offer::SendNow(true)));
    assert!(matches!(
        overlay.offer(vec![(0.0, 0.0, 10.0, 10.0)], start),
        Offer::SendNow(_)
    ));

    // Show then hide inside one interval: the hide is queued as the
    // latest state, never dropped, and flushes on the trailing edge.
    let telegram_generation = match telegram.offer(false, start + Duration::from_millis(1)) {
        Offer::Queued { generation, .. } => generation,
        _ => panic!("telegram hide must queue, not drop"),
    };
    // Overlay clear ("none" as empty rects) likewise wins its slot.
    let overlay_generation = match overlay.offer(Vec::new(), start + Duration::from_millis(1)) {
        Offer::Queued { generation, .. } => generation,
        _ => panic!("overlay clear must queue, not drop"),
    };
    assert_eq!(
        telegram.take_due(telegram_generation, start + IPC_FAST_INTERVAL),
        Some(false)
    );
    assert_eq!(
        overlay.take_due(overlay_generation, start + IPC_FAST_INTERVAL),
        Some(Vec::new())
    );

    // Wiring: boot owns a separate coalescer per state type, monitor
    // streams keep their own dropping throttle, and state messages
    // are not throttled at dispatch.
    let boot = include_str!("boot.rs");
    for needle in [
        "let telegram_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let internal_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let overlay_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let last_ipc_monitor = Mutex::new(Instant::now() - IPC_FAST_INTERVAL)",
        "&telegram_state,",
        "&internal_state,",
        "send_coalesced(&overlay_state, &proxy, BrowserEvent::OverlayRegion(rects))",
    ] {
        assert!(boot.contains(needle), "boot wiring missing: {needle}");
    }
    // Navigation/reload cancels queued state from the old page and
    // clears the overlay clip, so nothing stale flushes over the
    // new page (Ctrl+R starts clean).
    for needle in [
        "cancel_coalesced(&nav_telegram_state)",
        "cancel_coalesced(&nav_internal_state)",
        "cancel_coalesced(&nav_overlay_state)",
        "nav_proxy.send_event(BrowserEvent::OverlayRegion(Vec::new()))",
    ] {
        assert!(boot.contains(needle), "navigation clear missing: {needle}");
    }
}

#[test]
fn overlay_clear_and_invalidate_paths_exist() {
    // Invalidating is always safe, including with no cached region
    // and twice in a row (child show then hide, reload after that).
    crate::shell::overlay::invalidate_overlay_region();
    crate::shell::overlay::invalidate_overlay_region();

    let overlay = include_str!("overlay.rs").to_lowercase();
    let event_loop = include_str!("event_loop.rs");

    // Clear: an empty/none region removes the clip (null region) so
    // the child webviews are raised again.
    assert!(
        overlay.contains("setwindowrgn(main_hwnd, std::ptr::null_mut()"),
        "empty overlay region must clear the window region"
    );
    // The cache can be forgotten on both Windows and non-Windows.
    assert!(
        overlay.matches("fn invalidate_overlay_region").count() >= 2,
        "invalidate_overlay_region needs windows and non-windows variants"
    );
    assert!(overlay.contains("last_overlay_region.with(|cache| *cache.borrow_mut() = none)"));
    // Wired: child create/show/hide re-applies the stored overlay
    // with force, which invalidates the cache first, so an identical
    // region is re-clipped and re-raised instead of skipped as a
    // cache hit with stale z-order.
    for needle in [
        "use crate::shell::overlay::{apply_overlay_region, invalidate_overlay_region};",
        "fn apply_stored_overlay(",
        "let mut overlay_rects: Vec<(f64, f64, f64, f64)> = Vec::new();",
    ] {
        assert!(event_loop.contains(needle), "event wiring missing: {needle}");
    }
    assert!(
        event_loop.matches("invalidate_overlay_region();").count() >= 1,
        "forced overlay re-apply must invalidate the region cache"
    );
    assert!(
        event_loop.matches("if child_changed {").count() >= 2,
        "both internal and telegram show/hide must re-apply the overlay"
    );
}

#[test]
fn browser_args_pin_without_bare_ignore_cert() {
    let args = decode(BROWSER_ARGS);
    assert!(args.starts_with("--ignore-certificate-errors-spki-list="));
    assert!(!args.split_whitespace().any(|a| a == "--ignore-certificate-errors"));
}


#[test]
fn machine_id_parser_accepts_only_real_ids() {
    assert_eq!(
        parse_machine_id("0123456789abcdef0123456789abcdef\n").as_deref(),
        Some("0123456789abcdef0123456789abcdef")
    );
    assert_eq!(
        parse_machine_id("01234567-89AB-CDEF-0123-456789ABCDEF").as_deref(),
        Some("0123456789abcdef0123456789abcdef")
    );
    assert!(parse_machine_id("").is_none());
    assert!(parse_machine_id("not-a-machine-id").is_none());
    assert!(parse_machine_id("00000000000000000000000000000000").is_none());
    assert!(parse_machine_id("0123456789abcdef").is_none());
}

#[test]
fn dmi_parser_rejects_placeholders() {
    assert_eq!(parse_dmi_value("  ABC-123 \n").as_deref(), Some("abc-123"));
    assert!(parse_dmi_value("To be filled by O.E.M.").is_none());
    assert!(parse_dmi_value("Not Specified").is_none());
    assert!(parse_dmi_value("00000000-0000-0000-0000-000000000000").is_none());
    assert!(parse_dmi_value("").is_none());
    assert!(parse_dmi_value("has space").is_none());
    assert!(parse_dmi_value("has|pipe").is_none());
}

#[test]
fn ioreg_parser_extracts_uuid_and_serial() {
    let output = "    \"IOPlatformUUID\" = \"12345678-1234-1234-1234-123456789ABC\"\n    \"IOPlatformSerialNumber\" = \"C02ABC123DEF\"\n";
    assert_eq!(
        parse_ioreg_value(output, "IOPlatformUUID").as_deref(),
        Some("12345678-1234-1234-1234-123456789abc")
    );
    assert_eq!(
        parse_ioreg_value(output, "IOPlatformSerialNumber").as_deref(),
        Some("c02abc123def")
    );
    assert!(parse_ioreg_value(output, "IOPlatformMissing").is_none());
    assert!(parse_ioreg_value("", "IOPlatformUUID").is_none());
    let placeholder = "\"IOPlatformUUID\" = \"00000000-0000-0000-0000-000000000000\"";
    assert!(parse_ioreg_value(placeholder, "IOPlatformUUID").is_none());
}

#[test]
fn tracer_pid_parser_and_verdict() {
    let clean = "Name:\tapp\nTracerPid:\t0\nUid:\t1000\n";
    assert_eq!(parse_tracer_pid(clean), Some(0));
    assert_eq!(tracer_pid_verdict(parse_tracer_pid(clean)), CheckVerdict::Clean);
    let traced = "Name:\tapp\nTracerPid:\t4242\n";
    assert_eq!(parse_tracer_pid(traced), Some(4242));
    assert_eq!(
        tracer_pid_verdict(parse_tracer_pid(traced)),
        CheckVerdict::Confirmed("tracer_pid_present")
    );
    assert_eq!(parse_tracer_pid("Name:\tapp\n"), None);
    assert_eq!(parse_tracer_pid("TracerPid:\tgarbage\n"), None);
    assert_eq!(
        tracer_pid_verdict(None),
        CheckVerdict::Unknown("tracer_pid_unknown")
    );
}

#[test]
fn marker_file_roundtrip_temp_rename_and_delete() {
    let dir = std::env::temp_dir().join(format!(
        "elite-marker-test-{}-{}",
        process::id(),
        unix_now().as_nanos()
    ));
    let path = dir.join("ban-marker");
    assert_eq!(read_marker_file(&path), None);
    assert!(write_marker_file(&path, "v2.marker-one"));
    assert_eq!(read_marker_file(&path).as_deref(), Some("v2.marker-one"));
    #[cfg(unix)]
    {
        use std::os::unix::fs::PermissionsExt;
        let mode = std::fs::metadata(&path).unwrap().permissions().mode() & 0o777;
        assert_eq!(mode, 0o600);
    }
    // Overwrite goes through temp + rename and leaves no temp behind.
    assert!(write_marker_file(&path, "v2.marker-two"));
    assert_eq!(read_marker_file(&path).as_deref(), Some("v2.marker-two"));
    let leftovers: Vec<_> = std::fs::read_dir(&dir)
        .unwrap()
        .filter_map(|entry| entry.ok())
        .filter(|entry| entry.file_name().to_string_lossy().contains(".tmp-"))
        .collect();
    assert!(leftovers.is_empty());
    assert!(delete_marker_file(&path));
    assert_eq!(read_marker_file(&path), None);
    assert!(delete_marker_file(&path));
    // Corrupt marker fails closed: invalid sentinel, never None.
    std::fs::write(&path, [0xff, 0xfe, 0xfd]).unwrap();
    assert_eq!(read_marker_file(&path).as_deref(), Some("invalid-marker"));
    std::fs::write(&path, "x".repeat(5000)).unwrap();
    assert_eq!(read_marker_file(&path).as_deref(), Some("invalid-marker"));
    let _ = std::fs::remove_dir_all(&dir);
}


fn vm_signals(
    smbios: &[&str],
    registry: &[&str],
    macs: &[&str],
    cpuid: Option<&str>,
) -> VmSignals {
    VmSignals {
        smbios_fields: smbios.iter().map(|s| s.to_string()).collect(),
        registry_guest_hits: registry.iter().map(|s| s.to_string()).collect(),
        mac_addresses: macs.iter().map(|s| s.to_string()).collect(),
        cpuid_hypervisor_vendor: cpuid.map(|s| s.to_string()),
    }
}

#[test]
fn vm_host_hyperv_vbs_wsl_is_clean() {
    // Bare-metal host with Hyper-V/VBS/WSL: Microsoft Hv CPUID,
    // Hyper-V vEthernet MAC and vmic* host services never block.
    let assessment = classify_vm(&vm_signals(
        &["LENOVO", "ASCN41WW", "LENOVO", "81S9", "LNVNB161216"],
        &[
            "SYSTEM\\CurrentControlSet\\Services\\vmicheartbeat",
            "SYSTEM\\CurrentControlSet\\Services\\vmci",
        ],
        &["00:15:5d:63:53:bd", "64:32:a8:9c:ee:33"],
        Some("Microsoft Hv"),
    ));
    assert_eq!(assessment.verdict, CheckVerdict::Clean);
    assert_eq!(assessment.strong_families, 0);
    assert!(!assessment.cpuid_corroborating);
    assert!(assessment.mac_weak);
    // Microsoft manufacturer alone is bare-metal hardware too.
    assert_eq!(
        classify_vm(&vm_signals(&["Microsoft Corporation", "Surface Pro"], &[], &[], None))
            .verdict,
        CheckVerdict::Clean
    );
}

#[test]
fn vm_exact_smbios_guest_identities_block() {
    let guests: [&[&str]; 7] = [
        &["innotek GmbH", "VirtualBox", "Oracle Corporation"],
        &["VMware, Inc.", "VMware Virtual Platform", "VMware-56 4d"],
        &["QEMU", "Standard PC (Q35 + ICH9, 2009)"],
        &["SeaBIOS", "Bochs", "Standard PC (i440FX + PIIX, 1996)"],
        &["Parallels Software International Inc.", "Parallels Virtual Platform"],
        &["Xen", "HVM domU"],
        &["Microsoft Corporation", "Virtual Machine"],
    ];
    for fields in guests {
        let assessment = classify_vm(&vm_signals(fields, &[], &[], None));
        assert!(assessment.smbios_exact, "fields: {:?}", fields);
        assert_eq!(
            assessment.verdict,
            CheckVerdict::Confirmed("virtual_machine_detected"),
            "fields: {:?}",
            fields
        );
    }
}

#[test]
fn vm_two_strong_families_block() {
    // Generic SMBIOS guest marker plus guest registry: two strong.
    assert_eq!(
        classify_vm(&vm_signals(
            &["ACME", "Virtual Machine"],
            &["SYSTEM\\CurrentControlSet\\Services\\VBoxGuest"],
            &[],
            None,
        ))
        .verdict,
        CheckVerdict::Confirmed("virtual_machine_detected")
    );
    // Hyper-V guest parameters key plus the generic marker.
    assert_eq!(
        classify_vm(&vm_signals(
            &["ACME", "Virtual Machine"],
            &["SOFTWARE\\Microsoft\\Virtual Machine\\Guest\\Parameters"],
            &["00:15:5d:00:00:01"],
            Some("Microsoft Hv"),
        ))
        .verdict,
        CheckVerdict::Confirmed("virtual_machine_detected")
    );
}

#[test]
fn vm_one_strong_plus_cpuid_corroboration_blocks() {
    assert_eq!(
        classify_vm(&vm_signals(
            &["ACME", "Virtual Machine"],
            &[],
            &[],
            Some("VMwareVMware"),
        ))
        .verdict,
        CheckVerdict::Confirmed("virtual_machine_detected")
    );
    assert_eq!(
        classify_vm(&vm_signals(
            &["ACME", "Tower"],
            &["SYSTEM\\CurrentControlSet\\Services\\qemu-ga"],
            &[],
            Some("KVMKVMKVM"),
        ))
        .verdict,
        CheckVerdict::Confirmed("virtual_machine_detected")
    );
}

#[test]
fn vm_weak_and_single_signals_never_block() {
    // Empty, CPUID alone, MAC alone, CPUID + MAC.
    assert_eq!(
        classify_vm(&VmSignals::default()).verdict,
        CheckVerdict::Clean
    );
    assert_eq!(
        classify_vm(&vm_signals(&[], &[], &[], Some("VMwareVMware"))).verdict,
        CheckVerdict::Clean
    );
    assert_eq!(
        classify_vm(&vm_signals(&[], &[], &["00:0c:29:aa:bb:cc"], None)).verdict,
        CheckVerdict::Clean
    );
    assert_eq!(
        classify_vm(&vm_signals(
            &[],
            &[],
            &["08:00:27:aa:bb:cc"],
            Some("VBoxVBoxVBox"),
        ))
        .verdict,
        CheckVerdict::Clean
    );
    // One strong family alone, and one strong plus weak MAC only:
    // leftover guest tools or a generic marker never block alone.
    assert_eq!(
        classify_vm(&vm_signals(&["ACME", "Virtual Machine"], &[], &[], None)).verdict,
        CheckVerdict::Clean
    );
    assert_eq!(
        classify_vm(&vm_signals(
            &[],
            &["SOFTWARE\\VMware, Inc.\\VMware Tools"],
            &["00:50:56:aa:bb:cc"],
            None,
        ))
        .verdict,
        CheckVerdict::Clean
    );
    // Microsoft Hv never corroborates a single strong family.
    assert_eq!(
        classify_vm(&vm_signals(
            &["ACME", "Virtual Machine"],
            &[],
            &["00:15:5d:aa:bb:cc"],
            Some("Microsoft Hv"),
        ))
        .verdict,
        CheckVerdict::Clean
    );
}

#[test]
fn error_html_has_csp_meta() {
    let html = decode(ERROR_HTML);
    assert!(html.contains("Content-Security-Policy"));
    assert!(html.contains("default-src 'none'"));
}

#[test]
fn telegram_navigation_exact_origin_only() {
    assert_eq!(TELEGRAM_URL, "https://web.telegram.org/");
    assert!(telegram_navigation_allowed(TELEGRAM_URL));
    assert!(telegram_navigation_allowed("https://web.telegram.org/k/"));
    assert!(telegram_navigation_allowed("https://web.telegram.org/a/#-100123"));
    assert!(telegram_navigation_allowed("https://web.telegram.org:443/k/?x=1"));
    assert!(!telegram_navigation_allowed("http://web.telegram.org/"));
    assert!(!telegram_navigation_allowed("https://web.telegram.org:8443/"));
    assert!(!telegram_navigation_allowed("https://sub.web.telegram.org/"));
    assert!(!telegram_navigation_allowed(
        "https://web.telegram.org.evil.example/"
    ));
    assert!(!telegram_navigation_allowed("https://evilweb.telegram.org/"));
    assert!(!telegram_navigation_allowed("https://telegram.org/"));
    assert!(!telegram_navigation_allowed("https://t.me/example"));
    assert!(!telegram_navigation_allowed(
        "https://web.telegram.org@evil.example/"
    ));
    assert!(!telegram_navigation_allowed("https://localhost:666/"));
    assert!(!telegram_navigation_allowed("https://127.0.0.1:666/"));
    assert!(!telegram_navigation_allowed("https://muse.ai/"));
    assert!(!telegram_navigation_allowed("https://www.facebook.com/"));
    assert!(!telegram_navigation_allowed("about:blank"));
    assert!(!telegram_navigation_allowed("data:text/html,example"));
    assert!(!telegram_navigation_allowed("javascript:alert(1)"));
}

#[test]
fn telegram_internal_ipc_carries_no_url() {
    assert_eq!(
        parse_telegram_internal("true\n10,20,800,600"),
        Some((true, 10.0, 20.0, 800.0, 600.0))
    );
    assert_eq!(
        parse_telegram_internal("false\n0,0,0,0"),
        Some((false, 0.0, 0.0, 0.0, 0.0))
    );
    assert_eq!(
        parse_telegram_internal("false"),
        Some((false, 0.0, 0.0, 0.0, 0.0))
    );
    // A URL in the payload is rejected, never followed.
    assert_eq!(
        parse_telegram_internal("https://web.telegram.org/\ntrue\n0,0,1,1"),
        None
    );
    assert_eq!(parse_telegram_internal("yes\n0,0,1,1"), None);
    assert_eq!(parse_telegram_internal("true\n1,2,3"), None);
    assert_eq!(parse_telegram_internal("true\n1,2,3,4,5"), None);
    assert_eq!(parse_telegram_internal("true\nNaN,0,1,1"), None);
    assert_eq!(parse_telegram_internal("true\ninf,0,1,1"), None);
    assert_eq!(parse_telegram_internal(""), None);
}
