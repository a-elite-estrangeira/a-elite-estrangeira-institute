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
use crate::shell::shell_log::log;
use crate::shell::url_policy::url_host;
use crate::shell::webviews::{with_browser_args, with_light_theme};

pub(crate) const LINKEDIN_URL: &str = "https://www.linkedin.com/feed/";

pub(crate) fn linkedin_navigation_allowed(url: &str) -> bool {
    outbound_allowlist_entry_allowed(LINKEDIN_OUTBOUND)
        && ipc_origin_allowed(url, &[("https", "www.linkedin.com", Some(443))])
}

pub(crate) const LINKEDIN_SESSION_JS: &str = r#"(function(){if(window.__careerSessionInstalled)return;window.__careerSessionInstalled=true;var last='';function state(){if(location.protocol!=='https:'||location.hostname!=='www.linkedin.com')return 'unknown';var path=location.pathname||'/';var loginForm=!!document.querySelector('form input[type="password"],input#username,input[name="session_key"]');var checkpoint=/^\/(checkpoint|authwall)(\/|$)/.test(path);if(/^\/(login|uas\/login)(\/|$)/.test(path)||loginForm||checkpoint)return 'expired';var accountNav=!!document.querySelector('.global-nav__me,.global-nav__me-photo,[data-control-name="nav.settings"],a[href*="/mynetwork/"],button[aria-label="Me"],button[aria-label="Eu"]');return accountNav?'active':'unknown';}function report(){var next=state();if(next===last)return;last=next;if(window.ipc)window.ipc.postMessage('linkedin_session\n'+next);}report();setInterval(report,5000);document.addEventListener('DOMContentLoaded',report);new MutationObserver(function(){report();}).observe(document.documentElement,{childList:true,subtree:true});})();"#;

pub(crate) fn linkedin_browser_args() -> String {
    format!("{} --lang=pt-BR --accept-lang=pt-BR", browser_args_with_cdp_offset(4))
}

pub(crate) fn build_linkedin_webview(
    window: &Window,
    bounds: Rect,
    request_id: &str,
    proxy: EventLoopProxy<BrowserEvent>,
) -> Result<(WebView, WebContext), wry::Error> {
    let nav_id = request_id.to_owned();
    let allow = move |nav_url: String| {
        if linkedin_navigation_allowed(&nav_url) {
            return true;
        }
        let blocked_host = url_host(&nav_url).unwrap_or("no-host");
        let event = format!("{} host={}", decode(EVENT_NAVIGATION_BLOCKED), blocked_host);
        log("warning", &event, &nav_id);
        false
    };
    let ipc_id = request_id.to_owned();
    let last_ipc = Mutex::new(Instant::now() - IPC_FAST_INTERVAL);
    let data_dir = profile_data_dir("linkedin");
    let _ = std::fs::create_dir_all(&data_dir);
    let mut context = WebContext::new(Some(data_dir));
    let builder = WebViewBuilder::new_with_web_context(&mut context)
        .with_url(LINKEDIN_URL)
        .with_bounds(bounds)
        .with_visible(true);
    with_light_theme(with_browser_args(builder, linkedin_browser_args()))
        .with_permission_handler(|_| PermissionResponse::Deny)
        .with_navigation_handler(allow)
        .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
        .with_initialization_script(LINKEDIN_SESSION_JS)
        .with_ipc_handler(move |request| {
            if !ipc_origin_allowed(
                &request.uri().to_string(),
                &[("https", "www.linkedin.com", Some(443))],
            ) {
                log("warning", &decode(EVENT_MONITOR_RESPONSE_REJECTED), &ipc_id);
                return;
            }
            if !ipc_throttle_ok(&last_ipc, IPC_FAST_INTERVAL) {
                log("warning", &decode(EVENT_IPC_THROTTLED), &ipc_id);
                return;
            }
            if let Some(state) = request.body().strip_prefix("linkedin_session\n") {
                if matches!(state, "active" | "expired" | "unknown") {
                    let _ = proxy.send_event(BrowserEvent::LinkedInSession(state.to_string()));
                }
            }
        })
        .build_as_child(window)
        .map(|webview| (webview, context))
}
