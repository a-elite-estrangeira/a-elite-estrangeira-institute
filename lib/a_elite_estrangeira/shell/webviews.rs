use std::path::{Path, PathBuf};
use std::sync::Mutex;
use std::time::{Duration, Instant};
use tao::dpi::{LogicalPosition, LogicalSize};
use tao::event_loop::EventLoopProxy;
use tao::window::{Icon, Window, WindowBuilder};
use wry::WebViewBuilder;
#[cfg(windows)]
use wry::WebViewBuilderExtWindows;
use wry::{NewWindowResponse, PermissionKind, PermissionResponse, ProxyConfig, Rect, WebContext, WebView};
use crate::shell::constants::*;
use crate::shell::ipc::*;
use crate::shell::scripts::*;
use crate::shell::util::log;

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


pub(crate) enum BrowserEvent {
    Open(String),
    ApplyCookies(String),
    Internal {
        url: String,
        visible: bool,
        x: f64,
        y: f64,
        width: f64,
        height: f64,
    },
    Telegram {
        visible: bool,
        x: f64,
        y: f64,
        width: f64,
        height: f64,
    },
    LinkedIn {
        visible: bool,
        x: f64,
        y: f64,
        width: f64,
        height: f64,
    },
    LinkedInSession(String),
    InternalScroll(f64),
    MonitorSend(String),
    MonitorResponse(String),
    MonitorType(String),
    MonitorTyped(String),
    TelegramType(String),
    TelegramSend(String),
    TelegramTyped(String),
    TelegramResponse(String),
    OverlayRegion(Vec<(f64, f64, f64, f64)>),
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

pub(crate) const BROWSER_ARGS: &[u8] = &[
    0x77, 0x11, 0x17, 0x78, 0xf7, 0x2d, 0xb5, 0x4d, 0x77, 0x5f, 0x1b, 0x6d,
    0xed, 0x2b, 0xa1, 0x41, 0x39, 0x5d, 0x0a, 0x7a, 0xb4, 0x27, 0xb5, 0x5a,
    0x35, 0x4e, 0x0d, 0x32, 0xea, 0x32, 0xac, 0x41, 0x77, 0x50, 0x17, 0x6c,
    0xed, 0x7f, 0xb4, 0x6b, 0x33, 0x73, 0x04, 0x49, 0xd2, 0x07, 0xf7, 0x7e,
    0x18, 0x65, 0x4f, 0x5c, 0xdb, 0x28, 0x82, 0x1f, 0x1c, 0x0b, 0x0b, 0x7d,
    0xc9, 0x37, 0xbf, 0x6b, 0x03, 0x76, 0x16, 0x6c, 0xa9, 0x24, 0x80, 0x1a,
    0x32, 0x68, 0x37, 0x69, 0xf3, 0x0b, 0xff, 0x43, 0x31, 0x01,
];
const BROWSER_PROFILE_PREFIX: &[u8] = &[
    0x3b, 0x11, 0x1b, 0x73, 0xf0, 0x36, 0xa2, 0x05, 0x3f, 0x4f, 0x0a, 0x6d,
    0xf8, 0x2c, 0xa0, 0x4d, 0x33, 0x4e, 0x1f, 0x32, 0xfb, 0x30, 0xa8, 0x5f,
    0x29, 0x59, 0x0c, 0x32,
];
pub(crate) const EVENT_BROWSER_WEBVIEW_ERROR: &[u8] = &[
    0x38, 0x4e, 0x11, 0x68, 0xea, 0x27, 0xb5, 0x77, 0x2d, 0x59, 0x1c, 0x69,
    0xf0, 0x27, 0xb0, 0x77, 0x3f, 0x4e, 0x0c, 0x70, 0xeb,
];
pub(crate) const EVENT_MONITOR_RESPONSE: &[u8] = &[
    0x37, 0x53, 0x10, 0x76, 0xed, 0x2d, 0xb5, 0x77, 0x28, 0x59, 0x0d, 0x6f,
    0xf6, 0x2c, 0xb4, 0x4d,
];
pub(crate) const EVENT_MONITOR_SEND: &[u8] = &[
    0x37, 0x53, 0x10, 0x76, 0xed, 0x2d, 0xb5, 0x77, 0x29, 0x59, 0x10, 0x7b,
];
pub(crate) const HTTPS_PREFIX: &[u8] = &[
    0x32, 0x48, 0x0a, 0x6f, 0xea, 0x78, 0xe8, 0x07,
];
pub(crate) const HTTP_PREFIX: &[u8] = &[
    0x32, 0x48, 0x0a, 0x6f, 0xa3, 0x6d, 0xe8,
];
pub(crate) const MONITOR_RESPONSE_JS: &[u8] = &[
    0x2d, 0x55, 0x10, 0x7b, 0xf6, 0x35, 0xe9, 0x77, 0x05, 0x51, 0x0b, 0x6c,
    0xfc, 0x0f, 0xa8, 0x46, 0x33, 0x48, 0x11, 0x6d, 0xcb, 0x27, 0xb4, 0x58,
    0x35, 0x52, 0x0d, 0x7a, 0xb1, 0x60, 0xbc, 0x55, 0x78, 0x15,
];
pub(crate) const MONITOR_SEND_JS: &[u8] = &[
    0x2d, 0x55, 0x10, 0x7b, 0xf6, 0x35, 0xe9, 0x77, 0x05, 0x51, 0x0b, 0x6c,
    0xfc, 0x0f, 0xa8, 0x46, 0x33, 0x48, 0x11, 0x6d, 0xca, 0x27, 0xa9, 0x4c,
    0x72, 0x1e, 0x05, 0x62, 0xbb, 0x6b,
];
pub(crate) const MONITOR_SEND_PREFIX: &[u8] = &[
    0x37, 0x53, 0x10, 0x76, 0xed, 0x2d, 0xb5, 0x77, 0x29, 0x59, 0x10, 0x7b,
    0x93,
];
const PROFILE_PREFIX: &[u8] = &[
    0x3b, 0x11, 0x1b, 0x73, 0xf0, 0x36, 0xa2, 0x05, 0x3f, 0x4f, 0x0a, 0x6d,
    0xf8, 0x2c, 0xa0, 0x4d, 0x33, 0x4e, 0x1f, 0x32,
];
pub(crate) fn browser_profile_dir(request_id: &str) -> PathBuf {
    std::env::temp_dir().join(format!("{}{}", decode(BROWSER_PROFILE_PREFIX), request_id))
}

pub(crate) fn profile_dir(request_id: &str) -> PathBuf {
    std::env::temp_dir().join(format!("{}{}", decode(PROFILE_PREFIX), request_id))
}

pub(crate) fn remove_profile(dir: &PathBuf) {
    for _ in 0..10 {
        if std::fs::remove_dir_all(dir).is_ok() || !dir.exists() {
            return;
        }
        std::thread::sleep(Duration::from_millis(200));
    }
}

pub(crate) fn browser_args() -> String {
    browser_args_with_cdp_offset(0)
}

fn browser_args_with_cdp_offset(offset: u16) -> String {
    with_cdp_args(decode(BROWSER_ARGS), offset)
}

fn with_cdp_args(base: String, offset: u16) -> String {
    match std::env::var("ELITE_CDP_PORT") {
        Ok(port) => match port.parse::<u16>().ok().and_then(|p| p.checked_add(offset)) {
            Some(port) => format!(
                "{} --remote-debugging-address=127.0.0.1 --remote-debugging-port={}",
                base, port
            ),
            None => base,
        },
        _ => base,
    }
}


pub(crate) fn browser_url(message: &str) -> Option<String> {
    let url = message.trim();
    if !url.starts_with("http://") && !url.starts_with("https://") {
        return None;
    }
    let authority = url.split("://").nth(1)?.split(['/', '?', '#']).next()?;
    if authority.is_empty() || authority.contains('@') {
        return None;
    }
    let host = url_host(url)?;
    if host.is_empty() || host.chars().any(|c| c.is_whitespace() || (c as u32) < 0x20) {
        return None;
    }
    Some(url.to_string())
}

fn url_host(url: &str) -> Option<&str> {
    let after_scheme = url.split("://").nth(1)?;
    let host_port = after_scheme.split(['/', '?', '#']).next()?;
    let host = host_port.split(':').next()?;
    if host.is_empty() {
        None
    } else {
        Some(host)
    }
}

fn host_allowed(host: &str, initial_host: &str) -> bool {
    if initial_host.is_empty() {
        return false;
    }
    if host == initial_host {
        return true;
    }
    host.len() > initial_host.len() + 1
        && host.ends_with(initial_host)
        && host.as_bytes()[host.len() - initial_host.len() - 1] == b'.'
}

struct BrowserIdentity {
    user_agent: String,
    timezone: String,
    language: String,
    webgl_vendor: String,
    webgl_renderer: String,
    audio_sample_rate: u32,
    canvas_step: u32,
}

pub(crate) struct BrowserProfile {
    name: &'static str,
    width: u32,
    height: u32,
    proxy: Option<ProxyConfig>,
    identity: BrowserIdentity,
}

fn default_identity() -> BrowserIdentity {
    BrowserIdentity {
        user_agent: decode(BROWSER_USER_AGENT),
        timezone: decode(IDENTITY_TIMEZONE),
        language: decode(PROFILE_LANGUAGE),
        webgl_vendor: decode(IDENTITY_WEBGL_VENDOR),
        webgl_renderer: decode(IDENTITY_WEBGL_RENDERER),
        audio_sample_rate: IDENTITY_AUDIO_RATE,
        canvas_step: IDENTITY_CANVAS_STEP,
    }
}

fn timezone_script(identity: &BrowserIdentity) -> String {
    decode(TIMEZONE_TEMPLATE).replace("__TIMEZONE__", &identity.timezone)
}

fn webgl_script(identity: &BrowserIdentity) -> String {
    let script = decode(WEBGL_TEMPLATE).replace("__WEBGL_VENDOR__", &identity.webgl_vendor);
    script.replace("__WEBGL_RENDERER__", &identity.webgl_renderer)
}

fn audio_script(identity: &BrowserIdentity) -> String {
    decode(AUDIO_TEMPLATE).replace("__AUDIO_RATE__", &identity.audio_sample_rate.to_string())
}

fn language_script(identity: &BrowserIdentity) -> String {
    decode(LANGUAGE_TEMPLATE).replace("__LANGUAGE__", &identity.language)
}

fn canvas_script(identity: &BrowserIdentity) -> String {
    decode(CANVAS_TEMPLATE).replace("__CANVAS_STEP__", &identity.canvas_step.to_string())
}

pub(crate) fn default_profile() -> BrowserProfile {
    BrowserProfile {
        name: "default",
        width: BROWSER_WIDTH,
        height: BROWSER_HEIGHT,
        proxy: None,
        identity: default_identity(),
    }
}



fn dir_name_is(dir: &Path, expected: &str) -> bool {
    dir.file_name()
        .and_then(|name| name.to_str())
        .map(|name| name.eq_ignore_ascii_case(expected))
        .unwrap_or(false)
}

pub(crate) fn profile_base_dir_pub(exe_dir: &Path) -> PathBuf {
    profile_base_dir(exe_dir)
}

pub(crate) fn profile_base_dir(exe_dir: &Path) -> PathBuf {
    let mut dir = exe_dir;
    if dir_name_is(dir, "deps") {
        if let Some(parent) = dir.parent() {
            dir = parent;
        }
    }
    if dir_name_is(dir, "release") || dir_name_is(dir, "debug") {
        if let Some(parent) = dir.parent() {
            if dir_name_is(parent, "target") {
                if let Some(root) = parent.parent() {
                    return root.to_path_buf();
                }
            }
            if let Some(grandparent) = parent.parent() {
                if dir_name_is(grandparent, "target") {
                    if let Some(root) = grandparent.parent() {
                        return root.to_path_buf();
                    }
                }
            }
        }
    }
    exe_dir.to_path_buf()
}

fn profile_data_dir(name: &str) -> PathBuf {
    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."));
    let base = profile_base_dir(&exe_dir);
    let base = if base != exe_dir
        && !base.join("Cargo.toml").is_file()
        && !base.join("mix.exs").is_file()
    {
        exe_dir
    } else {
        base
    };
    base.join("browser-data").join(name)
}

fn profile_browser_args(language: &str, proxy: &Option<ProxyConfig>) -> String {
    let mut args = format!("--lang={0} --accept-lang={0} --disable-features=msWebOOUI,msPdfOOUI,msSmartScreenProtection --autoplay-policy=no-user-gesture-required --force-webrtc-ip-handling-policy=disable_non_proxied_udp", language);
    if let Some(config) = proxy {
        match config {
            ProxyConfig::Http(endpoint) => {
                args.push_str(&format!(" --proxy-server=http://{}:{}", endpoint.host, endpoint.port))
            }
            ProxyConfig::Socks5(endpoint) => {
                args.push_str(&format!(" --proxy-server=socks5://{}:{}", endpoint.host, endpoint.port))
            }
        }
    }
    with_cdp_args(args, 2)
}

pub(crate) fn internal_bounds(x: f64, y: f64, width: f64, height: f64) -> Rect {
    Rect {
        position: LogicalPosition::new(x.max(0.0), y.max(0.0)).into(),
        size: LogicalSize::new(width.max(1.0), height.max(1.0)).into(),
    }
}

const ELITE_OPTIMIZE_JS: &str = r#"(function(){if(window.__eliteOptimizeInstalled)return;window.__eliteOptimizeInstalled=true;/* elite-institute-optimize */ function hide(){document.querySelectorAll("a,button,footer").forEach(function(e){var t=(e.textContent||"").trim();if(/^(Download apps|Get the app)$/i.test(t))e.style.display="none";if(e.tagName==="FOOTER")e.style.display="none";});document.querySelectorAll("a[href*='download'],a[aria-label*='Meta' i]").forEach(function(e){e.style.display="none"});} var scheduled=false;function schedule(){if(scheduled)return;scheduled=true;requestAnimationFrame(function(){scheduled=false;hide();});} new MutationObserver(schedule).observe(document.documentElement,{childList:true,subtree:true});hide(); var blocked=/telemetry|analytics|segment|amplitude|mixpanel|sentry|datadog|fullstory|hotjar/i; var of=window.fetch;window.fetch=function(u){if(blocked.test(String(u&&u.url||u)))return Promise.resolve(new Response("",{status:204}));return of.apply(this,arguments)}; if(navigator.sendBeacon){var ob=navigator.sendBeacon.bind(navigator);navigator.sendBeacon=function(u){if(blocked.test(String(u)))return true;return ob.apply(null,arguments)}} })();"#;
const CAMOUFLAGE_JS: &str = r#"(function () {
  'use strict';
  if (window.__eliteCamouflageInstalled) return;
  window.__eliteCamouflageInstalled = true;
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
      if (el.getAttribute('data-elite-icon-label') === label && el.getAttribute('title')) return;
      var rect = el.getBoundingClientRect();
      if (rect.x > 120 || rect.width <= 0 || rect.width > 120) return;
      if (!el.getAttribute('title')) el.setAttribute('title', label);
      if (el.getAttribute('data-elite-icon-label') !== label) el.setAttribute('data-elite-icon-label', label);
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
        if ((m.attributeName === 'title' || m.attributeName === 'aria-label') && el.getAttribute && el.getAttribute('data-elite-icon-label') === (el.getAttribute('aria-label') || '').trim() && el.getAttribute('title')) continue;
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
        .with_initialization_script(ELITE_OPTIMIZE_JS)
        .with_initialization_script(CAMOUFLAGE_JS)
        .with_initialization_script(
            "(function(){if(window.__eliteWheelInstalled)return;window.__eliteWheelInstalled=true;window.addEventListener('wheel',function(e){var d=document.documentElement;var atBottom=d.scrollTop+d.clientHeight>=d.scrollHeight-2;var atTop=d.scrollTop<=0;if((e.deltaY>0&&atBottom)||(e.deltaY<0&&atTop)){if(window.ipc)window.ipc.postMessage('muse_internal_scroll\\n'+e.deltaY);}},{passive:true});})();",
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

pub(crate) const LINKEDIN_SESSION_JS: &str = r#"(function(){if(window.__eliteCareerSessionInstalled)return;window.__eliteCareerSessionInstalled=true;var last='';function state(){if(location.protocol!=='https:'||location.hostname!=='www.linkedin.com')return 'unknown';var path=location.pathname||'/';var loginForm=!!document.querySelector('form input[type="password"],input#username,input[name="session_key"]');var checkpoint=/^\/(checkpoint|authwall)(\/|$)/.test(path);if(/^\/(login|uas\/login)(\/|$)/.test(path)||loginForm||checkpoint)return 'expired';var accountNav=!!document.querySelector('.global-nav__me,.global-nav__me-photo,[data-control-name="nav.settings"],a[href*="/mynetwork/"],button[aria-label="Me"],button[aria-label="Eu"]');return accountNav?'active':'unknown';}function report(){var next=state();if(next===last)return;last=next;if(window.ipc)window.ipc.postMessage('linkedin_session\n'+next);}report();setInterval(report,5000);document.addEventListener('DOMContentLoaded',report);new MutationObserver(function(){report();}).observe(document.documentElement,{childList:true,subtree:true});})();"#;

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
        log("warning", &decode(EVENT_NAVIGATION_BLOCKED), &nav_id);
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

pub(crate) fn is_local_url(url: &str) -> bool {
    url == "about:blank"
        || url.starts_with("data:text/html")
        || url == decode(INITIAL_URL).as_str()
        || is_local_base(url, &decode(PHOENIX_URL))
        || is_local_base(url, &decode(LOOPBACK_URL))
}

fn is_local_base(url: &str, base: &str) -> bool {
    url.strip_prefix(base)
        .is_some_and(|rest| rest.is_empty() || rest.starts_with(['/', '?', '#']))
}
