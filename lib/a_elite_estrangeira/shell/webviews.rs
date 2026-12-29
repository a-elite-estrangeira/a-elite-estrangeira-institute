use std::sync::Mutex;
use std::time::Instant;
use tao::dpi::{LogicalPosition, LogicalSize};
use tao::event_loop::EventLoopProxy;
use tao::window::{Icon, Window, WindowBuilder};
use wry::WebViewBuilder;
#[cfg(windows)]
use wry::WebViewBuilderExtWindows;
use wry::{NewWindowResponse, PermissionKind, PermissionResponse, Rect, WebContext, WebView};
use crate::shell::constants::*;
use crate::shell::ipc::*;
use crate::shell::scripts::*;
use crate::shell::shell_log::log;

pub(crate) use crate::shell::browser_event::BrowserEvent;
pub(crate) use crate::shell::browser_profiles::{
    audio_script, browser_args, browser_args_with_cdp_offset, browser_profile_dir,
    canvas_script, default_profile, language_script, profile_base_dir, profile_browser_args,
    profile_data_dir, profile_dir, remove_profile, timezone_script, webgl_script,
    BrowserProfile, EVENT_BROWSER_WEBVIEW_ERROR, EVENT_MONITOR_RESPONSE,
    EVENT_MONITOR_SEND, HTTPS_PREFIX, HTTP_PREFIX, MONITOR_RESPONSE_JS, MONITOR_SEND_JS,
    MONITOR_SEND_PREFIX,
};
#[cfg(test)]
pub(crate) use crate::shell::browser_profiles::BROWSER_ARGS;
pub(crate) use crate::shell::url_policy::{browser_url, host_allowed, is_local_url, url_host};

pub(crate) fn with_browser_args<'a>(builder: WebViewBuilder<'a>, args: String) -> WebViewBuilder<'a> {
    #[cfg(windows)]
    {
        builder.with_additional_browser_args(args)
    }
    #[cfg(not(windows))]
    {
        let _ = args;
        builder
    }
}

pub(crate) fn with_light_theme<'a>(builder: WebViewBuilder<'a>) -> WebViewBuilder<'a> {
    #[cfg(windows)]
    {
        builder.with_theme(wry::Theme::Light)
    }
    #[cfg(not(windows))]
    {
        builder
    }
}



fn window_icon() -> Option<Icon> {
    Icon::from_rgba(
        include_bytes!(concat!(env!("CARGO_MANIFEST_DIR"), "/priv/native/icon-32.rgba")).to_vec(),
        32,
        32,
    )
    .ok()
}

pub(crate) fn with_icons(builder: WindowBuilder) -> WindowBuilder {
    let builder = builder.with_window_icon(window_icon());
    #[cfg(target_os = "windows")]
    let builder = {
        use tao::platform::windows::WindowBuilderExtWindows;
        builder.with_taskbar_icon(window_icon())
    };
    builder
}

pub(crate) fn internal_bounds(x: f64, y: f64, width: f64, height: f64) -> Rect {
    Rect {
        position: LogicalPosition::new(x.max(0.0), y.max(0.0)).into(),
        size: LogicalSize::new(width.max(1.0), height.max(1.0)).into(),
    }
}

const OPTIMIZE_JS: &str = r#"(function(){if(window.__optimizeInstalled)return;window.__optimizeInstalled=true;/* institute-optimize */ function hide(){document.querySelectorAll("a,button,footer").forEach(function(e){var t=(e.textContent||"").trim();if(/^(Download apps|Get the app)$/i.test(t))e.style.display="none";if(e.tagName==="FOOTER")e.style.display="none";});document.querySelectorAll("a[href*='download'],a[aria-label*='Meta' i]").forEach(function(e){e.style.display="none"});} var scheduled=false;function schedule(){if(scheduled)return;scheduled=true;requestAnimationFrame(function(){scheduled=false;hide();});} new MutationObserver(schedule).observe(document.documentElement,{childList:true,subtree:true});hide(); var blocked=/telemetry|analytics|segment|amplitude|mixpanel|sentry|datadog|fullstory|hotjar/i; var of=window.fetch;window.fetch=function(u){if(blocked.test(String(u&&u.url||u)))return Promise.resolve(new Response("",{status:204}));return of.apply(this,arguments)}; if(navigator.sendBeacon){var ob=navigator.sendBeacon.bind(navigator);navigator.sendBeacon=function(u){if(blocked.test(String(u)))return true;return ob.apply(null,arguments)}} })();"#;
const CAMOUFLAGE_JS: &str = r#"(function () {
  'use strict';
  if (window.__camouflageInstalled) return;
  window.__camouflageInstalled = true;
  var CSS = [
    'html.institute-dark-bg{color-scheme:dark!important;--bg-primary:var(--black,#000)!important;--bg-secondary:var(--black,#000)!important;--chat-background:var(--bg-secondary)!important;--background:var(--bg-primary)!important;--bg:var(--bg-primary)!important;--background-primary:var(--bg-primary)!important;--background-secondary:var(--bg-secondary)!important;--color-background:var(--bg-primary)!important;--sidebar:var(--bg-primary)!important;--sidebar-background:var(--bg-primary)!important;--surface:var(--ai-gray-1000,#28292b)!important;--card:var(--ai-gray-1000,#28292b)!important;--popover:var(--ai-gray-1000,#28292b)!important;--panel:var(--ai-gray-1000,#28292b)!important}',
    'html.institute-dark-bg body{background-color:var(--bg-primary);color:var(--text-primary,#fff)}',
    'html.institute-dark-bg .bg-bg-primary,html.institute-dark-bg .bg-bg-primary\\/60,html.institute-dark-bg .bg-bg-secondary{background-color:var(--bg-primary)}',
    'html.institute-dark-bg input:not(.bg-transparent),html.institute-dark-bg textarea:not(.bg-transparent),html.institute-dark-bg select,html.institute-dark-bg option,html.institute-dark-bg optgroup{background-color:var(--fill-primary,oklch(2.7% 0 0));border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg input::placeholder,html.institute-dark-bg textarea::placeholder{color:var(--text-tertiary,oklch(62.3% 0 0))}',
    'html.institute-dark-bg dialog:not(.bg-fill-dialog):not(.bg-fill-blur-thick),html.institute-dark-bg [role="dialog"]:not(.bg-fill-dialog):not(.bg-fill-blur-thick),html.institute-dark-bg [role="alertdialog"]:not(.bg-fill-dialog):not(.bg-fill-blur-thick){background:linear-gradient(105deg,oklch(100% 0 0/.09),oklch(100% 0 0/.03) 38%,oklch(100% 0 0/.015) 50%,oklch(100% 0 0/.08) 92%);backdrop-filter:blur(14px) saturate(1.25);-webkit-backdrop-filter:blur(14px) saturate(1.25);border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg [class*="bubble" i]:not(.bg-chat-user-bubble),html.institute-dark-bg [data-testid*="bubble" i]:not(.bg-chat-user-bubble){background-color:var(--hatch-agent-bubble-bg,oklch(2.7% 0 0));border-color:var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg menu:not(.bg-fill-blur-thick),html.institute-dark-bg [role="menu"]:not(.bg-fill-blur-thick),html.institute-dark-bg [role="menubar"]:not(.bg-fill-blur-thick),html.institute-dark-bg [role="listbox"]:not(.bg-fill-blur-thick),html.institute-dark-bg [popover]:not(.bg-fill-blur-thick),html.institute-dark-bg [class*="popover" i]:not(.bg-fill-blur-thick){background:linear-gradient(105deg,oklch(100% 0 0/.09),oklch(100% 0 0/.03) 38%,oklch(100% 0 0/.015) 50%,oklch(100% 0 0/.08) 92%);backdrop-filter:blur(14px) saturate(1.25);-webkit-backdrop-filter:blur(14px) saturate(1.25);border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg [role="tooltip"]:not(.bg-fill-blur-thick):not(.bg-fill-primary),html.institute-dark-bg [class*="tooltip" i]:not(.bg-fill-blur-thick):not(.bg-fill-primary){background-color:var(--fill-primary,oklch(2.7% 0 0));border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}'
  ].join('\n');
  var applying = false;
  var scheduled = false;
  var lastSig = '';
  function labelIcons() {
    document.querySelectorAll('[aria-label]').forEach(function (el) {
      var label = (el.getAttribute('aria-label') || '').trim();
      if (!label) return;
      if (el.getAttribute('data-icon-label') === label && el.getAttribute('title')) return;
      var rect = el.getBoundingClientRect();
      if (rect.x > 120 || rect.width <= 0 || rect.width > 120) return;
      if (!el.getAttribute('title')) el.setAttribute('title', label);
      if (el.getAttribute('data-icon-label') !== label) el.setAttribute('data-icon-label', label);
    });
  }
  function ensure() {
    var root = document.documentElement;
    if (!root) return;
    if (!root.classList.contains('institute-dark-bg')) root.classList.add('institute-dark-bg');
    if (!root.classList.contains('dark')) root.classList.add('dark');
    var style = document.getElementById('institute-dark-bg-style');
    if (!style) {
      style = document.createElement('style');
      style.id = 'institute-dark-bg-style';
    }
    if (style.textContent !== CSS) style.textContent = CSS;
    if (!style.isConnected) (document.head || root).appendChild(style);
    var sig = document.querySelectorAll('[aria-label]').length + '|' +
      window.innerWidth + 'x' + window.innerHeight;
    if (sig === lastSig) return;
    lastSig = sig;
    labelIcons();
  }
  function run() {
    scheduled = false;
    if (applying) return;
    applying = true;
    try { ensure(); } catch (e) {}
    applying = false;
  }
  function schedule() {
    if (applying || scheduled) return;
    scheduled = true;
    requestAnimationFrame(run);
  }
  run(); setInterval(run, 1000);
  document.addEventListener('DOMContentLoaded', schedule);
  new MutationObserver(function (mutations) {
    if (applying) return;
    for (var i = 0; i < mutations.length; i++) {
      var m = mutations[i];
      if (m.type === 'attributes') {
        var el = m.target;
        if (m.attributeName === 'class' && el === document.documentElement && el.classList.contains('institute-dark-bg') && el.classList.contains('dark')) continue;
        if ((m.attributeName === 'title' || m.attributeName === 'aria-label') && el.getAttribute && el.getAttribute('data-icon-label') === (el.getAttribute('aria-label') || '').trim() && el.getAttribute('title')) continue;
        schedule();
        return;
      }
      if (m.type === 'childList' && (m.addedNodes.length || m.removedNodes.length)) {
        schedule();
        return;
      }
    }
  }).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'aria-label', 'title'] });
})();"#;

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
