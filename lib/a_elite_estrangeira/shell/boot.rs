use std::process;
use std::sync::{Arc, Mutex};
use std::time::{Duration, Instant};

use tao::event_loop::EventLoopBuilder;
use tao::window::WindowBuilder;
use wry::{NewWindowResponse, WebContext, WebViewBuilder};
#[cfg(target_os = "linux")]
use tao::platform::unix::WindowExtUnix;
#[cfg(target_os = "linux")]
use gtk::prelude::*;
#[cfg(target_os = "linux")]
use wry::WebViewBuilderExtUnix;

use crate::shell::event_loop::run;
use crate::shell::classification::CheckVerdict;
use crate::shell::constants::*;
use crate::shell::ipc::*;
use crate::shell::phoenix_process::*;
use crate::shell::scripts::{DRAG_NOTICE_JS, ELITE_PAGE_JS};
use crate::shell::security::*;
use crate::shell::util::{log, request_id};
use crate::shell::webviews::*;

fn send_coalesced(
    state: &Arc<Mutex<LatestWins<BrowserEvent>>>,
    proxy: &tao::event_loop::EventLoopProxy<BrowserEvent>,
    event: BrowserEvent,
) {
    let offer = state
        .lock()
        .unwrap_or_else(|e| e.into_inner())
        .offer(event, Instant::now());
    match offer {
        Offer::SendNow(event) => {
            let _ = proxy.send_event(event);
        }
        Offer::Queued {
            flush_in,
            generation,
        } => {
            let state = Arc::clone(state);
            let proxy = proxy.clone();
            std::thread::spawn(move || {
                let mut wait = flush_in;
                loop {
                    std::thread::sleep(wait);
                    let (event, retry) = {
                        let mut guard = state.lock().unwrap_or_else(|e| e.into_inner());
                        (
                            guard.take_due(generation, Instant::now()),
                            guard.flush_wait(generation, Instant::now()),
                        )
                    };
                    if let Some(event) = event {
                        let _ = proxy.send_event(event);
                        return;
                    }
                    match retry {
                        Some(remaining) => wait = remaining,
                        None => return,
                    }
                }
            });
        }
        Offer::AlreadyQueued => {}
    }
}

fn cancel_coalesced(state: &Arc<Mutex<LatestWins<BrowserEvent>>>) {
    state.lock().unwrap_or_else(|e| e.into_inner()).cancel();
}

fn local_shell_script(script: &str) -> String {
    format!(
        "if(window.location.hostname==='localhost'||window.location.hostname==='127.0.0.1'){{\n{script}\n}}"
    )
}

fn waiting_html(phoenix_url: &str) -> String {
    format!(
        r#"<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src {phoenix_url}">
<title>A Elite Estrangeira</title>
<style>html,body{{margin:0;height:100%;background:#000;color:#fff;font-family:sans-serif}}main{{height:100%;display:flex;flex-direction:column;align-items:center;justify-content:center;gap:12px}}p{{margin:0;opacity:.75}}</style>
</head>
<body>
<main>
<h1>A Elite Estrangeira</h1>
<p id="waiting-status">Starting the local server...</p>
</main>
<script>
(function(){{
  var target = "{phoenix_url}";
  var swapped = false;
  function go(url) {{
    if (swapped) return;
    swapped = true;
    window.location.replace(url);
  }}
  window.__instituteMonitorResponse = function(message) {{
    if (message === "phoenix_down") {{
      document.getElementById("waiting-status").textContent =
        "The local server is not responding yet. Retrying...";
      return;
    }}
    if (typeof message === "string" && message.indexOf(target) === 0) go(message);
  }};
  function poll() {{
    if (swapped) return;
    fetch(target + "/api/v1/session/state", {{mode: "no-cors", cache: "no-store"}})
      .then(function() {{ go(target); }})
      .catch(function() {{ setTimeout(poll, 1000); }});
  }}
  poll();
}})();
</script>
</body>
</html>"#
    )
}

fn wait_for_phoenix_then_swap(
    proxy: tao::event_loop::EventLoopProxy<BrowserEvent>,
    request_id: String,
) {
    std::thread::spawn(move || {
        let started = Instant::now();
        let mut declared_down = false;
        loop {
            if phoenix_health_verified() {
                log("info", &decode(EVENT_PHOENIX_UP), &request_id);
                let _ = proxy.send_event(BrowserEvent::MonitorResponse(decode(PHOENIX_URL)));
                return;
            }
            if !declared_down && started.elapsed() >= Duration::from_secs(45) {
                declared_down = true;
                log("error", &decode(EVENT_PHOENIX_DOWN), &request_id);
                let _ =
                    proxy.send_event(BrowserEvent::MonitorResponse("phoenix_down".to_string()));
            }
            std::thread::sleep(if declared_down {
                Duration::from_secs(5)
            } else {
                Duration::from_secs(1)
            });
        }
    });
}

pub(crate) fn boot() {
    let request_id = request_id();
    match virtual_machine_verdict(&request_id) {
        CheckVerdict::Clean => {}
        CheckVerdict::Confirmed(reason) | CheckVerdict::Unknown(reason) => {
            force_shutdown(reason, &request_id)
        }
    }
    if hardware_banned(&request_id) {
        process::exit(1);
    }
    match debugger_verdict(&request_id) {
        CheckVerdict::Clean => {}
        CheckVerdict::Confirmed(reason) | CheckVerdict::Unknown(reason) => {
            force_shutdown(reason, &request_id)
        }
    }
    if check_ifeo(&request_id) {
        force_shutdown("unexpected_ifeo", &request_id);
    }
    drop_dangerous_privileges(&request_id);
    let text_baseline = snapshot_text_section();
    log("info", &decode(EVENT_STARTED), &request_id);
    log_component_inventory(&request_id);

    let event_loop = EventLoopBuilder::<BrowserEvent>::with_user_event().build();
    let proxy = event_loop.create_proxy();
    let window = with_icons(WindowBuilder::new().with_title(&decode(TITLE)).with_visible(false).with_maximized(true))
        .build(&event_loop)
        .unwrap();
    let main_id = window.id();

    let dir = profile_dir(&request_id);
    let _ = std::fs::create_dir_all(&dir);
    let mut context = WebContext::new(Some(dir.clone()));

    let phoenix_ready = phoenix_up_quick();
    let builder = WebViewBuilder::new_with_web_context(&mut context)
        .with_initialization_script(local_shell_script(DRAG_NOTICE_JS))
        .with_initialization_script(local_shell_script(ELITE_PAGE_JS));
    let builder = if phoenix_ready {
        log("info", &decode(EVENT_PHOENIX_UP), &request_id);
        builder.with_url(&decode(PHOENIX_URL))
    } else {
        builder.with_html(waiting_html(&decode(PHOENIX_URL)))
    };

    let nav_id = request_id.clone();
    let nav_proxy = proxy.clone();
    let health_proxy = proxy.clone();
    let ipc_id = request_id.clone();
    let last_ipc = Mutex::new(Instant::now() - IPC_MIN_INTERVAL);
    let last_ipc_monitor = Mutex::new(Instant::now() - IPC_FAST_INTERVAL);
    let telegram_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)));
    let linkedin_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)));
    let internal_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)));
    let overlay_state = Arc::new(Mutex::new(LatestWins::new(IPC_FAST_INTERVAL)));
    let nav_telegram_state = Arc::clone(&telegram_state);
    let nav_linkedin_state = Arc::clone(&linkedin_state);
    let nav_internal_state = Arc::clone(&internal_state);
    let nav_overlay_state = Arc::clone(&overlay_state);
    let webview = match with_browser_args(builder, browser_args())
        .with_navigation_handler(move |url: String| {
            if is_local_url(&url) {
                cancel_coalesced(&nav_telegram_state);
                cancel_coalesced(&nav_linkedin_state);
                cancel_coalesced(&nav_internal_state);
                cancel_coalesced(&nav_overlay_state);
                if !url.contains("/illuminati-mission-control") {
                    let _ = nav_proxy.send_event(BrowserEvent::Internal {
                        url: "https://muse.ai".to_string(),
                        visible: false,
                        x: 0.0,
                        y: 0.0,
                        width: 0.0,
                        height: 0.0,
                    });
                }
                if !url.contains("/illuminati-bhv-telegram") {
                    let _ = nav_proxy.send_event(BrowserEvent::Telegram {
                        visible: false,
                        x: 0.0,
                        y: 0.0,
                        width: 0.0,
                        height: 0.0,
                    });
                }
                if !url.contains("/illuminati-career-control") {
                    let _ = nav_proxy.send_event(BrowserEvent::LinkedIn {
                        visible: false,
                        x: 0.0,
                        y: 0.0,
                        width: 0.0,
                        height: 0.0,
                    });
                }
                let _ = nav_proxy.send_event(BrowserEvent::OverlayRegion(Vec::new()));
                return true;
            }
            log("warning", &decode(EVENT_NAVIGATION_BLOCKED), &nav_id);
            false
        })
        .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
        .with_ipc_handler(move |request| {
            if !ipc_origin_allowed(&request.uri().to_string(), IPC_LOCAL_ORIGINS) {
                log("warning", &decode(EVENT_IPC_INVALID_MESSAGE), &ipc_id);
                return;
            }
            let body = request.body();
            let fast = body.starts_with("monitor_type\n")
                || body.starts_with("monitor_typed\n")
                || body.starts_with("monitor_send\n")
                || body.starts_with("telegram_type\n")
                || body.starts_with("telegram_send\n");
            let state = body.starts_with("overlay_region\n")
                || body.starts_with("telegram_internal\n")
                || body.starts_with("linkedin_internal\n")
                || body.starts_with("muse_internal\n");
            let throttled = if fast {
                !ipc_throttle_ok(&last_ipc_monitor, IPC_FAST_INTERVAL)
            } else if state {
                false
            } else {
                !ipc_throttle_ok(&last_ipc, IPC_MIN_INTERVAL)
            };
            if throttled {
                log("warning", &decode(EVENT_IPC_THROTTLED), &ipc_id);
                return;
            }
            if let Some(rest) = body.strip_prefix("muse_cookies_apply\n") { let _ = proxy.send_event(BrowserEvent::ApplyCookies(rest.to_string())); } else if let Some(rest) = body.strip_prefix("overlay_region\n") {
                let rest = rest.trim();
                let rects: Vec<(f64, f64, f64, f64)> = if rest.is_empty() || rest == "none" {
                    Vec::new()
                } else {
                    rest.split(['\n', ';'])
                        .take(256)
                        .filter_map(|line| {
                            let mut nums = line.split(',').map(|v| v.trim().parse::<f64>());
                            match (nums.next(), nums.next(), nums.next(), nums.next()) {
                                (Some(Ok(x)), Some(Ok(y)), Some(Ok(width)), Some(Ok(height)))
                                    if x.is_finite()
                                        && y.is_finite()
                                        && width.is_finite()
                                        && height.is_finite()
                                        && width > 0.0
                                        && height > 0.0 =>
                                {
                                    Some((x, y, width, height))
                                }
                                _ => None,
                            }
                        })
                        .collect()
                };
                send_coalesced(&overlay_state, &proxy, BrowserEvent::OverlayRegion(rects));
            } else if let Some(rest) = body.strip_prefix("telegram_internal\n") {
                match parse_telegram_internal(rest) {
                    Some((visible, x, y, width, height)) => {
                        send_coalesced(
                            &telegram_state,
                            &proxy,
                            BrowserEvent::Telegram {
                                visible,
                                x,
                                y,
                                width,
                                height,
                            },
                        );
                    }
                    None => {
                        log("warning", &decode(EVENT_IPC_INVALID_MESSAGE), &ipc_id);
                    }
                }
            } else if let Some(rest) = body.strip_prefix("linkedin_internal\n") {
                match parse_linkedin_internal(rest) {
                    Some((visible, x, y, width, height)) => {
                        send_coalesced(
                            &linkedin_state,
                            &proxy,
                            BrowserEvent::LinkedIn {
                                visible,
                                x,
                                y,
                                width,
                                height,
                            },
                        );
                    }
                    None => {
                        log("warning", &decode(EVENT_IPC_INVALID_MESSAGE), &ipc_id);
                    }
                }
            } else if let Some(rest) = body.strip_prefix("muse_internal\n") {
                let mut parts = rest.splitn(3, '\n');
                let url = parts.next().unwrap_or("");
                let visible = parts.next().unwrap_or("false") == "true";
                let bounds = parts.next().unwrap_or("0,0,0,0");
                let mut nums = bounds.split(',').map(|v| v.trim().parse::<f64>().unwrap_or(0.0));
                let x = nums.next().unwrap_or(0.0);
                let y = nums.next().unwrap_or(0.0);
                let width = nums.next().unwrap_or(0.0);
                let height = nums.next().unwrap_or(0.0);
                match browser_url(url) {
                    Some(url) => {
                        send_coalesced(
                            &internal_state,
                            &proxy,
                            BrowserEvent::Internal {
                                url,
                                visible,
                                x,
                                y,
                                width,
                                height,
                            },
                        );
                    }
                    None => {
                        log("warning", &decode(EVENT_BROWSER_URL_REJECTED), &ipc_id);
                    }
                }
            } else if let Some(text) = body.strip_prefix(&decode(MONITOR_SEND_PREFIX)) {
                let _ = proxy.send_event(BrowserEvent::MonitorSend(text.to_string())); } else if let Some(text) = body.strip_prefix("monitor_type\n") { let _ = proxy.send_event(BrowserEvent::MonitorType(text.to_string())); } else if let Some(text) = body.strip_prefix("monitor_typed\n") { let _ = proxy.send_event(BrowserEvent::MonitorTyped(text.to_string())); } else if let Some(text) = body.strip_prefix("telegram_send\n") { let _ = proxy.send_event(BrowserEvent::TelegramSend(text.to_string())); } else if let Some(text) = body.strip_prefix("telegram_type\n") { let _ = proxy.send_event(BrowserEvent::TelegramType(text.to_string()));
            } else if body.starts_with(&decode(HTTP_PREFIX)) || body.starts_with(&decode(HTTPS_PREFIX)) {
                match browser_url(body) {
                    Some(url) => {
                        let _ = proxy.send_event(BrowserEvent::Open(url));
                    }
                    None => {
                        log("warning", &decode(EVENT_BROWSER_URL_REJECTED), &ipc_id);
                    }
                }
            } else {
                log("warning", &decode(EVENT_IPC_INVALID_MESSAGE), &ipc_id);
            }
        })
        .build_main(&window)
    {
        Ok(webview) => webview,
        Err(error) => {
            log("error", &decode(EVENT_WEBVIEW_ERROR), &request_id);
            eprintln!("{}{}", decode(WEBVIEW_ERROR_PREFIX), error);
            stop_phoenix_global(&request_id);
            drop(context);
            remove_profile(&dir);
            process::exit(1);
        }
    };
    window.set_visible(true);
    log("info", &decode(EVENT_WEBVIEW_OPENED), &request_id);
    start_phoenix_watchdog(request_id.clone());
    if !phoenix_ready {
        wait_for_phoenix_then_swap(health_proxy, request_id.clone());
    }
    let checks_id = request_id.clone();
    std::thread::spawn(move || {
        check_loaded_modules(&checks_id);
        check_thread_starts(&checks_id);
        check_text_integrity(&text_baseline, &checks_id);
        check_text_on_disk(&text_baseline, &checks_id);
        if check_ifeo(&checks_id) {
            force_shutdown("unexpected_ifeo", &checks_id);
        }
        check_appinit(&checks_id);
        check_import_table(&checks_id);
        check_module_enumeration_cross(&checks_id);
        check_thread_enumeration_cross(&checks_id);
        start_periodic_checks(checks_id, text_baseline);
    });
    run(event_loop, request_id, main_id, window, webview, context, dir);
}

trait BuildMain {
    fn build_main(self, window: &tao::window::Window) -> wry::Result<wry::WebView>;
}
#[cfg(not(target_os = "linux"))]
impl BuildMain for WebViewBuilder<'_> {
    fn build_main(self, window: &tao::window::Window) -> wry::Result<wry::WebView> {
        self.build(window)
    }
}
#[cfg(target_os = "linux")]
impl BuildMain for WebViewBuilder<'_> {
    fn build_main(self, window: &tao::window::Window) -> wry::Result<wry::WebView> {
        let vbox = window.gtk_window().child().expect("gtk vbox").downcast::<gtk::Box>().expect("gtk box");
        self.build_gtk(&vbox)
    }
}
