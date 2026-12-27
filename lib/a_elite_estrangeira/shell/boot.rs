use std::process;
use std::sync::{Arc, Mutex};
use std::time::Instant;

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
use crate::shell::scripts::{DRAG_NOTICE_JS, ELITE_PAGE_JS, ERROR_HTML};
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

    if !phoenix_up_quick() {
        if let Some(child) = spawn_phoenix(&request_id) {
            *PHOENIX_CHILD.lock().unwrap_or_else(|e| e.into_inner()) = Some(child);
        }
    }
    let builder = if phoenix_up() {
        log("info", &decode(EVENT_PHOENIX_UP), &request_id);
        WebViewBuilder::new_with_web_context(&mut context).with_initialization_script(DRAG_NOTICE_JS).with_initialization_script(ELITE_PAGE_JS).with_url(&decode(PHOENIX_URL))
    } else {
        log("error", &decode(EVENT_PHOENIX_DOWN), &request_id);
        WebViewBuilder::new_with_web_context(&mut context).with_html(&decode(ERROR_HTML))
    };

    let nav_id = request_id.clone();
    let nav_proxy = proxy.clone();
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

    check_loaded_modules(&request_id);
    check_thread_starts(&request_id);
    check_text_integrity(&text_baseline, &request_id);
    check_text_on_disk(&text_baseline, &request_id);
    if check_ifeo(&request_id) {
        force_shutdown("unexpected_ifeo", &request_id);
    }
    check_appinit(&request_id);
    check_import_table(&request_id);
    check_module_enumeration_cross(&request_id);
    check_thread_enumeration_cross(&request_id);
    start_periodic_checks(request_id.clone(), text_baseline);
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
