use std::sync::Mutex;
use std::time::Instant;
use tao::event_loop::EventLoopProxy;
use tao::window::Window;
use wry::WebViewBuilder;
use wry::{NewWindowResponse, PermissionKind, PermissionResponse, WebContext, WebView};
use crate::shell::browser_event::BrowserEvent;
use crate::shell::browser_profiles::{
    audio_script, canvas_script, language_script, profile_browser_args, profile_data_dir,
    timezone_script, webgl_script, BrowserProfile,
};
use crate::shell::constants::*;
use crate::shell::ipc::*;
use crate::shell::scripts::*;
use crate::shell::shell_log::log;
use crate::shell::url_policy::{host_allowed, is_local_url, url_host};
use crate::shell::camouflage_script::CAMOUFLAGE_JS;
use crate::shell::webviews::with_browser_args;

pub(crate) fn build_browser_webview(
    window: &Window,
    url: &str,
    request_id: &str,
    proxy: EventLoopProxy<BrowserEvent>,
    profile: &BrowserProfile,
) -> Result<(WebView, WebContext), wry::Error> {
    let nav_id = request_id.to_owned();
    let initial_host = url_host(url).unwrap_or("").to_owned();
    let allow = move |nav_url: String| {
        if is_local_url(&nav_url) {
            log("info", &decode(EVENT_BROWSER_NAVIGATED), &nav_id);
            return true;
        }
        if !initial_host.is_empty() {
            if let Some(host) = url_host(&nav_url) {
                if host_allowed(host, &initial_host) || host_allowed(host, &decode(FACEBOOK_HOST))
                    || host_allowed(host, &decode(INSTAGRAM_HOST)) || host_allowed(host, &decode(META_HOST)) {
                    log("info", &decode(EVENT_BROWSER_NAVIGATED), &nav_id);
                    return true;
                }
            }
        }
        let blocked_host = url_host(&nav_url).unwrap_or("no-host");
        let event = format!("{} host={}", decode(EVENT_NAVIGATION_BLOCKED), blocked_host);
        log("warning", &event, &nav_id);
        false
    };
    let ipc_id = request_id.to_owned();
    let last_ipc = Mutex::new(Instant::now() - IPC_MIN_INTERVAL);
    let data_dir = profile_data_dir(profile.name);
    let _ = std::fs::create_dir_all(&data_dir);
    let mut context = WebContext::new(Some(data_dir));
    let builder = WebViewBuilder::new_with_web_context(&mut context)
        .with_url(url)
        .with_user_agent(profile.identity.user_agent.clone());
    with_browser_args(
        builder,
        profile_browser_args(&profile.identity.language, &profile.proxy),
    )
    .with_permission_handler(|kind| match kind {
            PermissionKind::Geolocation
            | PermissionKind::Camera
            | PermissionKind::Microphone
            | PermissionKind::Sensors
            | PermissionKind::LocalFonts
            | PermissionKind::ClipboardRead
            | PermissionKind::DisplayCapture
            | PermissionKind::Notifications
            | PermissionKind::Midi
            | PermissionKind::MediaKeySystemAccess
            | PermissionKind::WindowManagement
            | PermissionKind::PointerLock
            | PermissionKind::AutomaticDownloads
            | PermissionKind::FileSystemAccess
            | PermissionKind::Other => PermissionResponse::Deny,
            _ => PermissionResponse::Default,
        })
        .with_navigation_handler(allow)
        .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
        .with_initialization_script(decode(MONITOR_JS))
        .with_initialization_script(CAMOUFLAGE_JS)
        .with_initialization_script(timezone_script(&profile.identity))
        .with_initialization_script(webgl_script(&profile.identity))
        .with_initialization_script(audio_script(&profile.identity))
        .with_initialization_script(language_script(&profile.identity))
        .with_initialization_script(canvas_script(&profile.identity))
        .with_ipc_handler(move |request| {
            if !ipc_muse_origin_allowed(&request.uri().to_string()) {
                log("warning", &decode(EVENT_MONITOR_RESPONSE_REJECTED), &ipc_id);
                return;
            }
            if !ipc_throttle_ok(&last_ipc, IPC_MIN_INTERVAL) {
                log("warning", &decode(EVENT_IPC_THROTTLED), &ipc_id);
                return;
            }
            if let Some(text) = request.body().strip_prefix("monitor_response\n") {
                let _ = proxy.send_event(BrowserEvent::MonitorResponse(text.to_string()));
            } else {
                log("warning", &decode(EVENT_IPC_INVALID_MESSAGE), &ipc_id);
            }
        })
        .build(window)
        .map(|webview| (webview, context))
}
