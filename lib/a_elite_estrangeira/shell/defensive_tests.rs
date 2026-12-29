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
    IPC_LOCAL_ORIGINS, LINKEDIN_OUTBOUND, TELEGRAM_OUTBOUND, ipc_muse_origin_allowed,
    ipc_origin_allowed, ipc_throttle_ok, muse_outbound_allowlist,
    outbound_allowlist_entry_allowed, parse_child_surface,
};
use crate::shell::scripts::{ERROR_HTML, TELEGRAM_CLONE_JS};
use crate::shell::security::{delete_marker_file, read_marker_file, write_marker_file};
use crate::shell::shell_log::unix_now;
use crate::shell::webviews::{
    BROWSER_ARGS, LINKEDIN_SESSION_JS, LINKEDIN_URL, TELEGRAM_URL,
    linkedin_navigation_allowed, profile_base_dir, telegram_navigation_allowed,
};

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
        format!("recovery-v1|{}|{}", fp, expiry).as_bytes(),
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
fn outbound_allowlist_is_tcp_443_outbound_only() {
    assert_eq!(
        TELEGRAM_OUTBOUND,
        ("web.telegram.org", "tcp", 443, "outbound")
    );
    assert_eq!(
        LINKEDIN_OUTBOUND,
        ("www.linkedin.com", "tcp", 443, "outbound")
    );
    assert!(outbound_allowlist_entry_allowed(TELEGRAM_OUTBOUND));
    assert!(outbound_allowlist_entry_allowed(LINKEDIN_OUTBOUND));
    for (host, protocol, port, direction) in muse_outbound_allowlist() {
        assert!(!host.is_empty());
        assert_eq!((protocol, port, direction), ("tcp", 443, "outbound"));
        assert!(outbound_allowlist_entry_allowed((
            &host, protocol, port, direction
        )));
    }
    assert!(!outbound_allowlist_entry_allowed((
        "web.telegram.org",
        "https",
        443,
        "outbound"
    )));
    assert!(!outbound_allowlist_entry_allowed((
        "web.telegram.org",
        "tcp",
        8443,
        "outbound"
    )));
    assert!(!outbound_allowlist_entry_allowed((
        "web.telegram.org",
        "tcp",
        443,
        "inbound"
    )));
    assert!(!outbound_allowlist_entry_allowed(("", "tcp", 443, "outbound")));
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

    let start = Instant::now();
    let mut telegram = LatestWins::new(IPC_FAST_INTERVAL);
    let mut linkedin = LatestWins::new(IPC_FAST_INTERVAL);
    let mut internal = LatestWins::new(IPC_FAST_INTERVAL);
    let mut overlay = LatestWins::new(IPC_FAST_INTERVAL);

    assert!(matches!(telegram.offer(true, start), Offer::SendNow(true)));
    assert!(matches!(linkedin.offer(true, start), Offer::SendNow(true)));
    assert!(matches!(internal.offer(true, start), Offer::SendNow(true)));
    assert!(matches!(
        overlay.offer(vec![(0.0, 0.0, 10.0, 10.0)], start),
        Offer::SendNow(_)
    ));

    let telegram_generation = match telegram.offer(false, start + Duration::from_millis(1)) {
        Offer::Queued { generation, .. } => generation,
        _ => panic!("telegram hide must queue, not drop"),
    };
    let linkedin_generation = match linkedin.offer(false, start + Duration::from_millis(1)) {
        Offer::Queued { generation, .. } => generation,
        _ => panic!("linkedin hide must queue, not drop"),
    };
    let overlay_generation = match overlay.offer(Vec::new(), start + Duration::from_millis(1)) {
        Offer::Queued { generation, .. } => generation,
        _ => panic!("overlay clear must queue, not drop"),
    };
    assert_eq!(
        telegram.take_due(telegram_generation, start + IPC_FAST_INTERVAL),
        Some(false)
    );
    assert_eq!(
        linkedin.take_due(linkedin_generation, start + IPC_FAST_INTERVAL),
        Some(false)
    );
    assert_eq!(
        overlay.take_due(overlay_generation, start + IPC_FAST_INTERVAL),
        Some(Vec::new())
    );

    let boot = include_str!("boot.rs");
    for needle in [
        "let telegram_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let linkedin_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let internal_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let overlay_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)))",
        "let last_ipc_monitor = Mutex::new(Instant::now() - IPC_FAST_INTERVAL)",
        "&telegram_state,",
        "&linkedin_state,",
        "&internal_state,",
        "body.starts_with(\"linkedin_internal\\n\")",
        "body.strip_prefix(\"linkedin_internal\\n\")",
        "BrowserEvent::LinkedIn {",
        "if !url.contains(\"/illuminati-career-control\") {",
        "send_coalesced(&overlay_state, &proxy, BrowserEvent::OverlayRegion(rects))",
    ] {
        assert!(boot.contains(needle), "boot wiring missing: {needle}");
    }
    for needle in [
        "cancel_coalesced(&nav_telegram_state)",
        "cancel_coalesced(&nav_linkedin_state)",
        "cancel_coalesced(&nav_internal_state)",
        "cancel_coalesced(&nav_overlay_state)",
        "nav_proxy.send_event(BrowserEvent::OverlayRegion(Vec::new()))",
    ] {
        assert!(boot.contains(needle), "navigation clear missing: {needle}");
    }
}

#[test]
fn overlay_clear_and_invalidate_paths_exist() {
    crate::shell::overlay::invalidate_overlay_region();
    crate::shell::overlay::invalidate_overlay_region();

    let overlay = include_str!("overlay.rs").to_lowercase();
    let event_loop = include_str!("event_loop.rs");

    assert!(
        overlay.contains("setwindowrgn(main_hwnd, std::ptr::null_mut()"),
        "empty overlay region must clear the window region"
    );
    assert!(
        overlay.matches("fn invalidate_overlay_region").count() >= 2,
        "invalidate_overlay_region needs windows and non-windows variants"
    );
    assert!(overlay.contains("last_overlay_region.with(|cache| *cache.borrow_mut() = none)"));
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
        event_loop.matches("if child_changed {").count() >= 3,
        "internal, telegram and linkedin show/hide must re-apply the overlay"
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
        "marker-test-{}-{}",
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
        parse_child_surface("true\n10,20,800,600"),
        Some((true, 10.0, 20.0, 800.0, 600.0))
    );
    assert_eq!(
        parse_child_surface("false\n0,0,0,0"),
        Some((false, 0.0, 0.0, 0.0, 0.0))
    );
    assert_eq!(
        parse_child_surface("false"),
        Some((false, 0.0, 0.0, 0.0, 0.0))
    );
    assert_eq!(
        parse_child_surface("https://web.telegram.org/\ntrue\n0,0,1,1"),
        None
    );
    assert_eq!(parse_child_surface("yes\n0,0,1,1"), None);
    assert_eq!(parse_child_surface("true\n1,2,3"), None);
    assert_eq!(parse_child_surface("true\n1,2,3,4,5"), None);
    assert_eq!(parse_child_surface("true\nNaN,0,1,1"), None);
    assert_eq!(parse_child_surface("true\ninf,0,1,1"), None);
    assert_eq!(parse_child_surface(""), None);
}

#[test]
fn linkedin_navigation_exact_origin_only() {
    assert_eq!(LINKEDIN_URL, "https://www.linkedin.com/feed/");
    assert!(linkedin_navigation_allowed(LINKEDIN_URL));
    assert!(linkedin_navigation_allowed("https://www.linkedin.com/feed/"));
    assert!(linkedin_navigation_allowed(
        "https://www.linkedin.com/in/example/"
    ));
    assert!(linkedin_navigation_allowed(
        "https://www.linkedin.com:443/login?x=1"
    ));
    assert!(!linkedin_navigation_allowed("http://www.linkedin.com/"));
    assert!(!linkedin_navigation_allowed(
        "https://www.linkedin.com:8443/"
    ));
    assert!(!linkedin_navigation_allowed("https://linkedin.com/"));
    assert!(!linkedin_navigation_allowed("https://api.linkedin.com/"));
    assert!(!linkedin_navigation_allowed(
        "https://www.linkedin.com.evil.example/"
    ));
    assert!(!linkedin_navigation_allowed(
        "https://evilwww.linkedin.com/"
    ));
    assert!(!linkedin_navigation_allowed(
        "https://www.linkedin.com@evil.example/"
    ));
    assert!(!linkedin_navigation_allowed("https://localhost:666/"));
    assert!(!linkedin_navigation_allowed("https://127.0.0.1:666/"));
    assert!(!linkedin_navigation_allowed("https://muse.ai/"));
    assert!(!linkedin_navigation_allowed("https://web.telegram.org/"));
    assert!(!linkedin_navigation_allowed("https://www.facebook.com/"));
    assert!(!linkedin_navigation_allowed("about:blank"));
    assert!(!linkedin_navigation_allowed("data:text/html,example"));
    assert!(!linkedin_navigation_allowed("javascript:alert(1)"));
}

#[test]
fn linkedin_internal_ipc_carries_no_url() {
    assert_eq!(
        parse_child_surface("true\n10,20,800,600"),
        Some((true, 10.0, 20.0, 800.0, 600.0))
    );
    assert_eq!(
        parse_child_surface("false\n0,0,0,0"),
        Some((false, 0.0, 0.0, 0.0, 0.0))
    );
    assert_eq!(
        parse_child_surface("false"),
        Some((false, 0.0, 0.0, 0.0, 0.0))
    );
    assert_eq!(
        parse_child_surface("https://www.linkedin.com/\ntrue\n0,0,1,1"),
        None
    );
    assert_eq!(parse_child_surface("yes\n0,0,1,1"), None);
    assert_eq!(parse_child_surface("true\n1,2,3"), None);
    assert_eq!(parse_child_surface("true\n1,2,3,4,5"), None);
    assert_eq!(parse_child_surface("true\nNaN,0,1,1"), None);
    assert_eq!(parse_child_surface("true\ninf,0,1,1"), None);
    assert_eq!(parse_child_surface(""), None);
}


#[test]
fn linkedin_child_has_no_injected_dark() {
    let webviews = include_str!("webviews.rs");
    fn segment<'a>(src: &'a str, start: &str, end: &str) -> &'a str {
        let from = src.find(start).unwrap_or_else(|| panic!("segment start missing: {start}"));
        let rest = &src[from..];
        let to = rest.find(end).unwrap_or_else(|| panic!("segment end missing: {end}"));
        &rest[..to]
    }
    let linkedin = segment(
        webviews,
        "pub(crate) fn build_linkedin_webview",
        "pub(crate) fn build_browser_webview",
    );
    for forbidden in [
        "LINKEDIN_DARK_JS",
        "LINKEDIN_BACKGROUND",
        "Theme::Dark",
        "institute-dark-bg",
        "with_dark_theme",
    ] {
        assert!(
            !linkedin.contains(forbidden),
            "linkedin child must not inject dark ({forbidden})"
        );
    }
    assert!(
        linkedin.contains(
            "with_light_theme(with_browser_args(builder, linkedin_browser_args()))"
        ),
        "linkedin light theme wiring missing"
    );
    assert!(
        webviews.contains("ipc_origin_allowed(url, &[(\"https\", \"www.linkedin.com\", Some(443))])"),
        "linkedin allowlist must stay intact"
    );
}


#[test]
fn linkedin_session_health_uses_visible_markers_only() {
    for needle in [
        "location.hostname!=='www.linkedin.com'",
        "input[type=\"password\"]",
        "global-nav__me",
        "linkedin_session\\n",
        "setInterval(report,5000)",
    ] {
        assert!(LINKEDIN_SESSION_JS.contains(needle), "session marker missing: {needle}");
    }
    for forbidden in ["document.cookie", "localStorage", "sessionStorage", "location.search"] {
        assert!(
            !LINKEDIN_SESSION_JS.contains(forbidden),
            "session health must not read {forbidden}"
        );
    }
    let webviews = include_str!("webviews.rs");
    let event_loop = include_str!("event_loop.rs");
    assert!(webviews.contains("profile_data_dir(\"linkedin\")"));
    assert!(webviews.contains("--lang=pt-BR --accept-lang=pt-BR"));
    assert!(webviews.contains("BrowserEvent::LinkedInSession(state.to_string())"));
    assert!(event_loop.contains("career-session-label"));
    assert!(event_loop.contains("Checkpoint and 2FA stay manual."));
}

#[test]
fn profile_base_dir_escapes_target_but_stays_beside_installed_exe() {
    use std::path::PathBuf;

    let project = PathBuf::from("house").join("project");
    assert_eq!(
        profile_base_dir(&project.join("target").join("release")),
        project.clone()
    );
    assert_eq!(
        profile_base_dir(&project.join("target").join("debug")),
        project.clone()
    );
    assert_eq!(
        profile_base_dir(
            &project
                .join("target")
                .join("x86_64-pc-windows-msvc")
                .join("release")
        ),
        project.clone()
    );
    assert_eq!(
        profile_base_dir(&project.join("target").join("release").join("deps")),
        project.clone()
    );
    assert_eq!(
        profile_base_dir(&project.join("TARGET").join("Release")),
        project.clone()
    );
    let installed = PathBuf::from("installed").join("institute");
    assert_eq!(profile_base_dir(&installed), installed);
    assert_eq!(profile_base_dir(&project), project);
    let release_only = PathBuf::from("house").join("release");
    assert_eq!(profile_base_dir(&release_only), release_only);
}

#[test]
fn telegram_clone_wiring_is_installed_only_in_the_telegram_child() {
    for needle in [
        "location.protocol === 'https:'",
        "location.hostname === 'web.telegram.org'",
        "window.__telegramCloneType",
        "window.__telegramCloneSend",
        "post('telegram_typed'",
        "post('telegram_response'",
    ] {
        assert!(TELEGRAM_CLONE_JS.contains(needle), "clone script missing: {needle}");
    }

    let webviews = include_str!("webviews.rs");
    let browser_event = include_str!("browser_event.rs");
    let boot = include_str!("boot.rs");
    let event_loop = include_str!("event_loop.rs");
    fn segment<'a>(src: &'a str, start: &str, end: &str) -> &'a str {
        let from = src.find(start).unwrap_or_else(|| panic!("segment start missing: {start}"));
        let rest = &src[from..];
        let to = rest.find(end).unwrap_or_else(|| panic!("segment end missing: {end}"));
        &rest[..to]
    }

    for needle in [
        "TelegramType(String),",
        "TelegramSend(String),",
        "TelegramTyped(String),",
        "TelegramResponse(String),",
    ] {
        assert!(browser_event.contains(needle), "clone event missing: {needle}");
    }

    let telegram_webview = include_str!("telegram_webview.rs");
    assert_eq!(
        telegram_webview
            .matches(".with_initialization_script(TELEGRAM_CLONE_JS)")
            .count(),
        1,
        "clone script must be installed exactly once"
    );
    assert!(
        !webviews.contains(".with_initialization_script(TELEGRAM_CLONE_JS)"),
        "clone script must live only in the telegram webview"
    );
    let telegram_start = telegram_webview
        .find("pub(crate) fn build_telegram_webview")
        .expect("telegram builder missing");
    let telegram = &telegram_webview[telegram_start..];
    for needle in [
        "proxy: EventLoopProxy<BrowserEvent>,",
        ".with_initialization_script(TELEGRAM_CLONE_JS)",
        "with_light_theme(with_browser_args(builder, browser_args_with_cdp_offset(3)))",
        "ipc_origin_allowed(",
        "&[(\"https\", \"web.telegram.org\", Some(443))]",
        "ipc_throttle_ok(&last_ipc, IPC_FAST_INTERVAL)",
        "request.body().strip_prefix(\"telegram_typed\\n\")",
        "BrowserEvent::TelegramTyped(text.to_string())",
        "request.body().strip_prefix(\"telegram_response\\n\")",
        "BrowserEvent::TelegramResponse(text.to_string())",
    ] {
        assert!(telegram.contains(needle), "telegram clone wiring missing: {needle}");
    }
    for forbidden in [
        "TELEGRAM_BALANCE_JS",
        "CAMOUFLAGE_JS",
        "MONITOR_JS",
        "OPTIMIZE_JS",
        "LINKEDIN_DARK_JS",
    ] {
        assert!(
            !telegram.contains(forbidden),
            "telegram child must not install {forbidden}"
        );
    }

    let internal = segment(
        webviews,
        "pub(crate) fn build_internal_webview",
        "pub(crate) const LINKEDIN_URL",
    );
    assert!(internal.contains(".with_initialization_script(decode(MONITOR_JS))"));
    assert!(internal.contains(".with_initialization_script(CAMOUFLAGE_JS)"));
    assert!(!internal.contains(".with_initialization_script(TELEGRAM_CLONE_JS)"));
    assert!(!internal.contains(".with_initialization_script(TELEGRAM_BALANCE_JS)"));

    for needle in [
        "body.starts_with(\"telegram_type\\n\")",
        "body.starts_with(\"telegram_send\\n\")",
        "body.strip_prefix(\"telegram_send\\n\")",
        "BrowserEvent::TelegramSend(text.to_string())",
        "body.strip_prefix(\"telegram_type\\n\")",
        "BrowserEvent::TelegramType(text.to_string())",
        "body.strip_prefix(\"monitor_type\\n\")",
        "body.strip_prefix(\"monitor_typed\\n\")",
    ] {
        assert!(boot.contains(needle), "boot clone wiring missing: {needle}");
    }

    for needle in [
        "BrowserEvent::TelegramSend(text)",
        "window.__telegramCloneSend",
        "BrowserEvent::TelegramType(text)",
        "window.__telegramCloneType",
        "BrowserEvent::TelegramTyped(text)",
        "window.__askAiTelegramType",
        "BrowserEvent::TelegramResponse(text)",
        "window.__instituteTelegramResponse",
        "window.__askAiType",
    ] {
        assert!(event_loop.contains(needle), "event loop clone wiring missing: {needle}");
    }
    let build_call = segment(event_loop, "build_telegram_webview(", ") {");
    assert!(
        build_call.contains("proxy"),
        "telegram child must be built with the event proxy: {build_call}"
    );
}

#[test]
fn muse_camouflage_keeps_dark_without_balance_or_3d() {
    let webviews = include_str!("webviews.rs");
    let camo_start = webviews
        .find("const CAMOUFLAGE_JS")
        .expect("Camouflage script missing");
    let camo_end = webviews[camo_start..]
        .find("pub(crate) fn build_internal_webview")
        .expect("Camouflage script end missing");
    let camo = &webviews[camo_start..camo_start + camo_end];

    for needle in ["institute-dark-bg", "color-scheme:dark"] {
        assert!(camo.contains(needle), "camouflage dark missing: {needle}");
    }
    assert!(
        camo.lines().any(|line| {
            let lower = line.to_lowercase();
            lower.contains("bubble") && lower.contains("background")
        }),
        "camouflage bubble background missing"
    );

    for forbidden in [
        "camo3dPass",
        "camoAllFloat",
        "camoOuterShake",
        "camouflageFloat",
        "perspective(",
        "rotateY(",
        "animation:",
    ] {
        assert!(
            !camo.contains(forbidden),
            "camouflage must not carry balance or 3D ({forbidden})"
        );
    }

    assert!(
        webviews.matches(".with_initialization_script(CAMOUFLAGE_JS)").count() >= 2,
        "Camouflage must stay installed on the internal and browser children"
    );
}

#[test]
fn scripts_carry_no_telegram_balance_or_camo_animation() {
    let scripts = include_str!("scripts.rs");
    for forbidden in [
        "TELEGRAM_BALANCE_JS",
        "camo3dPass",
        "camoAllFloat",
        "camoOuterShake",
        "camouflageFloat",
    ] {
        assert!(
            !scripts.contains(forbidden),
            "scripts.rs must not define balance or camo animation ({forbidden})"
        );
    }
}

#[test]
fn site_css_and_shared_clock_carry_no_camo_balance_or_3d() {
    let root = std::path::Path::new(env!("CARGO_MANIFEST_DIR"));
    let forbidden = [
        "camo3dPass",
        "camoAllFloat",
        "camoOuterShake",
        "camouflageFloat",
    ];
    let css_dir = root.join("assets").join("css");
    let mut checked = 0;
    for entry in std::fs::read_dir(&css_dir).expect("assets/css must exist") {
        let path = entry.expect("assets/css entry must be readable").path();
        if path.extension().is_some_and(|ext| ext == "css") {
            let css = std::fs::read_to_string(&path).expect("site stylesheet must be readable");
            checked += 1;
            for name in forbidden {
                assert!(
                    !css.contains(name),
                    "{} must not carry camo balance or 3D ({name})",
                    path.display()
                );
            }
        }
    }
    assert!(checked > 0, "no site stylesheet checked");
    let shared_clock = std::fs::read_to_string(
        root.join("lib")
            .join("a_elite_estrangeira_web")
            .join("plugs")
            .join("shared_clock.ex"),
    )
    .expect("shared_clock.ex must be readable");
    for name in forbidden {
        assert!(
            !shared_clock.contains(name),
            "shared_clock must not cull camo balance or 3D ({name})"
        );
    }
}
