use std::sync::Mutex;
use std::time::Instant;
use tao::event_loop::EventLoopProxy;
use tao::window::Window;
use wry::WebViewBuilder;
use wry::{NewWindowResponse, PermissionResponse, Rect, WebContext, WebView};
use crate::shell::browser_event::BrowserEvent;
use crate::shell::browser_profiles::{browser_args_with_cdp_offset, profile_data_dir};
use crate::shell::constants::*;
use crate::shell::ipc::*;
use crate::shell::scripts::TELEGRAM_CLONE_JS;
use crate::shell::shell_log::log;
use crate::shell::url_policy::url_host;
use crate::shell::webviews::{with_browser_args, with_light_theme};

pub(crate) const TELEGRAM_URL: &str = "https://web.telegram.org/";

pub(crate) fn telegram_navigation_allowed(url: &str) -> bool {
    outbound_allowlist_entry_allowed(TELEGRAM_OUTBOUND)
        && ipc_origin_allowed(url, &[("https", "web.telegram.org", Some(443))])
}

pub(crate) fn build_telegram_webview(
    window: &Window,
    bounds: Rect,
    request_id: &str,
    proxy: EventLoopProxy<BrowserEvent>,
) -> Result<(WebView, WebContext), wry::Error> {
    let nav_id = request_id.to_owned();
    let allow = move |nav_url: String| {
        if telegram_navigation_allowed(&nav_url) {
            return true;
        }
        let blocked_host = url_host(&nav_url).unwrap_or("no-host");
        let event = format!("{} host={}", decode(EVENT_NAVIGATION_BLOCKED), blocked_host);
        log("warning", &event, &nav_id);
        false
    };
    let ipc_id = request_id.to_owned();
    let last_ipc = Mutex::new(Instant::now() - IPC_FAST_INTERVAL);
    let data_dir = profile_data_dir("telegram");
    let _ = std::fs::create_dir_all(&data_dir);
    let mut context = WebContext::new(Some(data_dir));
    let builder = WebViewBuilder::new_with_web_context(&mut context)
        .with_url(TELEGRAM_URL)
        .with_bounds(bounds)
        .with_visible(true);
    with_light_theme(with_browser_args(builder, browser_args_with_cdp_offset(3)))
        .with_permission_handler(|_| PermissionResponse::Deny)
        .with_navigation_handler(allow)
        .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
        .with_initialization_script(TELEGRAM_CLONE_JS)
        .with_ipc_handler(move |request| {
            if !ipc_origin_allowed(
                &request.uri().to_string(),
                &[("https", "web.telegram.org", Some(443))],
            ) {
                log("warning", &decode(EVENT_MONITOR_RESPONSE_REJECTED), &ipc_id);
                return;
            }
            if !ipc_throttle_ok(&last_ipc, IPC_FAST_INTERVAL) {
                log("warning", &decode(EVENT_IPC_THROTTLED), &ipc_id);
                return;
            }
            if let Some(text) = request.body().strip_prefix("telegram_typed\n") {
                let _ = proxy.send_event(BrowserEvent::TelegramTyped(text.to_string()));
                return;
            }
            if let Some(text) = request.body().strip_prefix("telegram_response\n") {
                let _ = proxy.send_event(BrowserEvent::TelegramResponse(text.to_string()));
            }
        })
        .build_as_child(window)
        .map(|webview| (webview, context))
}
