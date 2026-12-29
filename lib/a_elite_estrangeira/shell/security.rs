use std::process;
use std::sync::atomic::{AtomicBool, AtomicU64, Ordering};
use std::time::{Duration, SystemTime, UNIX_EPOCH};
#[cfg(windows)]
use std::time::Instant;
use crate::shell::classification::*;
use crate::shell::constants::*;
use crate::shell::phoenix_process::stop_phoenix_global;
#[cfg(windows)]
use crate::shell::process_checks::*;
use crate::shell::shell_log::{log, unix_now};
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
pub(crate) use crate::shell::process_checks::{
    check_appinit, check_ifeo, check_import_table, check_loaded_modules,
    check_module_enumeration_cross,
    check_text_integrity, check_text_on_disk, check_thread_enumeration_cross,
    check_thread_starts, drop_dangerous_privileges, log_component_inventory,
    snapshot_text_section,
};
#[cfg(windows)]
pub(crate) use crate::shell::process_checks::{registry_key_exists, registry_string_value};

pub(crate) static SHUTDOWN_STARTED: AtomicBool = AtomicBool::new(false);

pub(crate) static LAST_CHECK_THREAD_DIED_LOG_MS: AtomicU64 = AtomicU64::new(0);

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
