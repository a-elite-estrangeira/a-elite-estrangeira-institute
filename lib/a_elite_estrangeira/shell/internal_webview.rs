use std::sync::Mutex;
use std::time::Instant;
use tao::event_loop::EventLoopProxy;
use tao::window::Window;
use wry::WebViewBuilder;
use wry::{NewWindowResponse, PermissionKind, PermissionResponse, Rect, WebContext, WebView};
use crate::shell::browser_event::BrowserEvent;
use crate::shell::browser_profiles::{browser_args_with_cdp_offset, profile_data_dir};
use crate::shell::camouflage_script::CAMOUFLAGE_JS;
use crate::shell::constants::*;
use crate::shell::ipc::*;
use crate::shell::scripts::*;
use crate::shell::shell_log::log;
use crate::shell::url_policy::{host_allowed, is_local_url, url_host};
use crate::shell::webviews::with_browser_args;

const OPTIMIZE_JS: &str = r#"(function(){if(window.__optimizeInstalled)return;window.__optimizeInstalled=true;/* institute-optimize */ function hide(){document.querySelectorAll("a,button,footer").forEach(function(e){var t=(e.textContent||"").trim();if(/^(Download apps|Get the app)$/i.test(t))e.style.display="none";if(e.tagName==="FOOTER")e.style.display="none";});document.querySelectorAll("a[href*='download'],a[aria-label*='Meta' i]").forEach(function(e){e.style.display="none"});} var scheduled=false;function schedule(){if(scheduled)return;scheduled=true;requestAnimationFrame(function(){scheduled=false;hide();});} new MutationObserver(schedule).observe(document.documentElement,{childList:true,subtree:true});hide(); var blocked=/telemetry|analytics|segment|amplitude|mixpanel|sentry|datadog|fullstory|hotjar/i; var of=window.fetch;window.fetch=function(u){if(blocked.test(String(u&&u.url||u)))return Promise.resolve(new Response("",{status:204}));return of.apply(this,arguments)}; if(navigator.sendBeacon){var ob=navigator.sendBeacon.bind(navigator);navigator.sendBeacon=function(u){if(blocked.test(String(u)))return true;return ob.apply(null,arguments)}} })();"#;

pub(crate) fn build_internal_webview(
    window: &Window,
    url: &str,
    bounds: Rect,
    request_id: &str,
    proxy: EventLoopProxy<BrowserEvent>,
) -> Result<(WebView, WebContext), wry::Error> {
    let nav_id = request_id.to_owned();
    let initial_host = url_host(url).unwrap_or("").to_owned();
    let allow = move |nav_url: String| {
        if is_local_url(&nav_url) {
            return true;
        }
        if !initial_host.is_empty() {
            if let Some(host) = url_host(&nav_url) {
                if host_allowed(host, &initial_host)
                    || host_allowed(host, &decode(FACEBOOK_HOST))
                    || host_allowed(host, &decode(INSTAGRAM_HOST))
                    || host_allowed(host, &decode(META_HOST))
                {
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
    let last_ipc = Mutex::new(Instant::now() - IPC_FAST_INTERVAL);
    let data_dir = profile_data_dir("internal");
    let _ = std::fs::create_dir_all(&data_dir);
    let mut context = WebContext::new(Some(data_dir));
    let builder = WebViewBuilder::new_with_web_context(&mut context)
        .with_url(url)
        .with_bounds(bounds)
        .with_visible(true);
    with_browser_args(builder, browser_args_with_cdp_offset(1))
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
        .with_initialization_script(OPTIMIZE_JS)
        .with_initialization_script(CAMOUFLAGE_JS)
        .with_initialization_script(
            "(function(){if(window.__wheelInstalled)return;window.__wheelInstalled=true;window.addEventListener('wheel',function(e){var d=document.documentElement;var atBottom=d.scrollTop+d.clientHeight>=d.scrollHeight-2;var atTop=d.scrollTop<=0;if((e.deltaY>0&&atBottom)||(e.deltaY<0&&atTop)){if(window.ipc)window.ipc.postMessage('muse_internal_scroll\\n'+e.deltaY);}},{passive:true});})();",
        )
        .with_ipc_handler(move |request| {
            if !ipc_muse_origin_allowed(&request.uri().to_string()) {
                log("warning", &decode(EVENT_MONITOR_RESPONSE_REJECTED), &ipc_id);
                return;
            }
            if !ipc_throttle_ok(&last_ipc, IPC_FAST_INTERVAL) {
                log("warning", &decode(EVENT_IPC_THROTTLED), &ipc_id);
                return;
            }
            if let Some(delta) = request.body().strip_prefix("muse_internal_scroll\n") {
                if let Ok(delta) = delta.trim().parse::<f64>() {
                    let _ = proxy.send_event(BrowserEvent::InternalScroll(delta));
                }
                return;
            }
            if let Some(text) = request.body().strip_prefix("monitor_typed\n") {
                let _ = proxy.send_event(BrowserEvent::MonitorTyped(text.to_string()));
                return;
            }
            if let Some(text) = request.body().strip_prefix("monitor_response\n") {
                let _ = proxy.send_event(BrowserEvent::MonitorResponse(text.to_string()));
            }
        })
        .build_as_child(window)
        .map(|webview| (webview, context))
}
