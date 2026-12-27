use std::path::PathBuf;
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

// Additional browser args (certificate pin, CDP) exist only on the Windows
// WebView2 backend. Other platforms keep the builder unchanged; the pin is
// therefore a Windows-only control and is never silently claimed elsewhere.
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
    // Second child slot (Telegram). No URL field on purpose: the shell
    // always loads the hardcoded Telegram origin.
    Telegram {
        visible: bool,
        x: f64,
        y: f64,
        width: f64,
        height: f64,
    },
    InternalScroll(f64),
    MonitorSend(String),
    MonitorResponse(String),
    MonitorType(String),
    MonitorTyped(String),
    OverlayRegion(Vec<(f64, f64, f64, f64)>),
}

fn window_icon() -> Option<Icon> {
    Icon::from_rgba(
        include_bytes!(concat!(env!("CARGO_MANIFEST_DIR"), "/priv/static/icon-32.rgba")).to_vec(),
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

// RAM layer brought back from the backup main.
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

// Remote debugging is opt-in through ELITE_CDP_PORT and bound to
// loopback only, so the Muse MCP prototype can drive the real
// interface inside the window during local testing.
pub(crate) fn browser_args() -> String {
    browser_args_with_cdp_offset(0)
}

// Each webview runs in its own WebView2 environment (separate user
// data folder), so each one needs its own CDP port: main = ELITE_CDP_PORT,
// internal = +1, browser/profile = +2, telegram = +3. Sharing one port
// would collide.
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



fn profile_data_dir(name: &str) -> PathBuf {
    std::env::current_exe()
        .ok()
        .and_then(|p| p.parent().map(|d| d.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."))
        .join("browser-data")
        .join(name)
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
  var FLOAT = 'html.institute-dark-bg button,html.institute-dark-bg a,html.institute-dark-bg svg';
  var PASS = 'html.institute-dark-bg [data-profile-banner] p,html.institute-dark-bg aside p,html.institute-dark-bg [role="complementary"] p,html.institute-dark-bg footer h2,html.institute-dark-bg footer p,html.institute-dark-bg footer li,html.institute-dark-bg footer a,html.institute-dark-bg [role="contentinfo"] h2,html.institute-dark-bg [role="contentinfo"] p,html.institute-dark-bg [role="contentinfo"] li,html.institute-dark-bg [role="contentinfo"] a';
  var CSS = [
    'html.institute-dark-bg{color-scheme:dark!important;--bg-primary:var(--black,#000)!important;--bg-secondary:var(--black,#000)!important;--chat-background:var(--bg-secondary)!important;--background:var(--bg-primary)!important;--bg:var(--bg-primary)!important;--background-primary:var(--bg-primary)!important;--background-secondary:var(--bg-secondary)!important;--color-background:var(--bg-primary)!important;--sidebar:var(--bg-primary)!important;--sidebar-background:var(--bg-primary)!important;--surface:var(--ai-gray-1000,#28292b)!important;--card:var(--ai-gray-1000,#28292b)!important;--popover:var(--ai-gray-1000,#28292b)!important;--panel:var(--ai-gray-1000,#28292b)!important}',
    'html.institute-dark-bg body{background-color:var(--bg-primary);color:var(--text-primary,#fff)}',
    'html.institute-dark-bg .bg-bg-primary,html.institute-dark-bg .bg-bg-primary\\/60,html.institute-dark-bg .bg-bg-secondary{background-color:var(--bg-primary)}',
    'html.institute-dark-bg input:not(.bg-transparent),html.institute-dark-bg textarea:not(.bg-transparent),html.institute-dark-bg select,html.institute-dark-bg option,html.institute-dark-bg optgroup{background-color:var(--fill-primary,oklch(2.7% 0 0));border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg input::placeholder,html.institute-dark-bg textarea::placeholder{color:var(--text-tertiary,oklch(62.3% 0 0))}',
    'html.institute-dark-bg dialog:not(.bg-fill-dialog):not(.bg-fill-blur-thick),html.institute-dark-bg [role="dialog"]:not(.bg-fill-dialog):not(.bg-fill-blur-thick),html.institute-dark-bg [role="alertdialog"]:not(.bg-fill-dialog):not(.bg-fill-blur-thick){background:linear-gradient(105deg,oklch(100% 0 0/.09),oklch(100% 0 0/.03) 38%,oklch(100% 0 0/.015) 50%,oklch(100% 0 0/.08) 92%);backdrop-filter:blur(14px) saturate(1.25);-webkit-backdrop-filter:blur(14px) saturate(1.25);border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg [class*="bubble" i]:not(.bg-chat-user-bubble),html.institute-dark-bg [data-testid*="bubble" i]:not(.bg-chat-user-bubble){background-color:var(--hatch-agent-bubble-bg,oklch(2.7% 0 0));border-color:var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg menu:not(.bg-fill-blur-thick),html.institute-dark-bg [role="menu"]:not(.bg-fill-blur-thick),html.institute-dark-bg [role="menubar"]:not(.bg-fill-blur-thick),html.institute-dark-bg [role="listbox"]:not(.bg-fill-blur-thick),html.institute-dark-bg [popover]:not(.bg-fill-blur-thick),html.institute-dark-bg [class*="popover" i]:not(.bg-fill-blur-thick){background:linear-gradient(105deg,oklch(100% 0 0/.09),oklch(100% 0 0/.03) 38%,oklch(100% 0 0/.015) 50%,oklch(100% 0 0/.08) 92%);backdrop-filter:blur(14px) saturate(1.25);-webkit-backdrop-filter:blur(14px) saturate(1.25);border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg [role="tooltip"]:not(.bg-fill-blur-thick):not(.bg-fill-primary),html.institute-dark-bg [class*="tooltip" i]:not(.bg-fill-blur-thick):not(.bg-fill-primary){background-color:var(--fill-primary,oklch(2.7% 0 0));border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    '@keyframes camo3dPass{0%{transform:perspective(900px) rotateY(-4deg) rotateX(1deg) translateX(-6px)}50%{transform:perspective(900px) rotateY(4deg) rotateX(-1deg) translateX(6px)}100%{transform:perspective(900px) rotateY(-4deg) rotateX(1deg) translateX(-6px)}}',
    '@keyframes camoAllFloat{0%,100%{transform:translateY(0)}50%{transform:translateY(-2px)}}',
    FLOAT + '{animation:camoAllFloat 2.8s ease-in-out infinite!important}',
    PASS + '{animation:camo3dPass 7s ease-in-out infinite!important;transform-style:preserve-3d}',
    '@keyframes instituteMsgOrbit{0%{transform:perspective(1100px) rotateY(0deg) translateZ(0)}25%{transform:perspective(1100px) rotateY(6deg) translateZ(14px)}50%{transform:perspective(1100px) rotateY(0deg) translateZ(22px)}75%{transform:perspective(1100px) rotateY(-6deg) translateZ(14px)}100%{transform:perspective(1100px) rotateY(0deg) translateZ(0)}}',
    '@keyframes instituteGlassScan{0%{background-position:120% 0}100%{background-position:-120% 0}}',
    'html.institute-dark-bg .institute-msg{background:linear-gradient(105deg,oklch(100% 0 0/.07),oklch(100% 0 0/.02) 38%,oklch(100% 0 0/.01) 50%,oklch(100% 0 0/.06) 92%)!important;backdrop-filter:blur(8px) saturate(1.2);-webkit-backdrop-filter:blur(8px) saturate(1.2);border:1px solid oklch(28.1% 0 0)!important;border-radius:26px 26px 26px 8px;animation:instituteMsgOrbit calc(14s / var(--camo-speed,1)) ease-in-out infinite;transform-style:preserve-3d;margin-bottom:18px;color:oklch(94.6% 0 0);box-shadow:inset 0 0 0 1px oklch(100% 0 0/.18),inset 18px 0 24px -18px oklch(100% 0 0/.35),inset -18px 0 24px -18px oklch(100% 0 0/.35),0 18px 42px oklch(0% 0 0/.55)}',
    'html.institute-dark-bg .institute-msg.institute-camo-spread{position:relative}',
    'html.institute-dark-bg .institute-msg p,html.institute-dark-bg .institute-msg li{color:inherit}',
    'html.institute-dark-bg .institute-camo-spread::after{content:"";position:absolute;inset:0;border-radius:inherit;pointer-events:none;background:linear-gradient(105deg,transparent 0%,oklch(100% 0 0/.05) 8%,oklch(100% 0 0/.05) 38%,oklch(100% 0 0/.01) 50%,oklch(100% 0 0/.05) 62%,oklch(100% 0 0/.05) 92%,transparent 100%);background-size:300% 100%;animation:instituteGlassScan calc(4.8s / var(--camo-speed,1)) ease-in-out infinite;opacity:calc(.35 * var(--institute-intensity,1))}',
    'html.institute-dark-bg .institute-camo-off,html.institute-dark-bg .institute-camo-off::after{animation-play-state:paused!important}',
    '@media (prefers-reduced-motion: reduce){' + FLOAT + ',' + PASS + ',html.institute-dark-bg .institute-msg,html.institute-dark-bg .institute-camo-spread::after{animation:none!important}}'
  ].join('\n');
  var applying = false;
  var scheduled = false;
  var lastSig = '';
  var camoIO = ('IntersectionObserver' in window) ? new IntersectionObserver(function (entries) {
    for (var i = 0; i < entries.length; i++) {
      entries[i].target.classList.toggle('institute-camo-off', !entries[i].isIntersecting);
    }
  }, { rootMargin: '600px 0px 600px 0px' }) : null;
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
    var sig = document.querySelectorAll('.hatch-chat-groupable-bubble').length + '|' +
      document.querySelectorAll('.institute-msg').length + '|' +
      document.querySelectorAll('[aria-label]').length + '|' +
      window.innerWidth + 'x' + window.innerHeight;
    if (sig === lastSig) return;
    lastSig = sig;
    labelIcons();
    markMessages();
  }
  function markMessages() {
    var all = document.querySelectorAll('.hatch-chat-groupable-bubble');
    var start = Math.max(0, all.length - 60);
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      if (i < start) {
        if (el.classList.contains('institute-msg')) { el.classList.remove('institute-msg', 'institute-camo-spread', 'institute-camo-off'); el.style.animationDelay = ''; if (camoIO) camoIO.unobserve(el); }
      } else {
        if (!el.classList.contains('institute-msg')) { el.classList.add('institute-msg', 'institute-camo-spread'); if (camoIO) camoIO.observe(el); }
        var d = ((i - start) % 3) * 1.6 + 's';
        if (el.style.animationDelay !== d) el.style.animationDelay = d;
      }
    }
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
        if (m.attributeName === 'class' && el.classList && el.classList.contains('institute-msg') && el.classList.contains('institute-camo-spread')) continue;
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

// Second child slot: Telegram Web. The URL is hardcoded here and never
// arrives over IPC, the profile is its own browser-data/telegram folder
// (profile_data_dir joins browser-data/<name> next to the executable),
// CDP is offset +3, every permission is denied, new windows are denied,
// and no Muse initialization script or IPC bridge is installed in this
// webview.
pub(crate) const TELEGRAM_URL: &str = "https://web.telegram.org/";

// Exact-origin allowlist: https + web.telegram.org + port 443, any path.
// Subdomains, lookalike hosts, userinfo, other ports, local pages and
// Meta hosts are all rejected; ipc_origin_allowed already refuses
// authorities containing '@' or a non-numeric port.
pub(crate) fn telegram_navigation_allowed(url: &str) -> bool {
    ipc_origin_allowed(url, &[("https", "web.telegram.org", Some(443))])
}

pub(crate) fn build_telegram_webview(
    window: &Window,
    bounds: Rect,
    request_id: &str,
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
    let data_dir = profile_data_dir("telegram");
    let _ = std::fs::create_dir_all(&data_dir);
    let mut context = WebContext::new(Some(data_dir));
    let builder = WebViewBuilder::new_with_web_context(&mut context)
        .with_url(TELEGRAM_URL)
        .with_bounds(bounds)
        .with_visible(true);
    with_browser_args(builder, browser_args_with_cdp_offset(3))
        .with_permission_handler(|_| PermissionResponse::Deny)
        .with_navigation_handler(allow)
        .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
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
    url == decode(INITIAL_URL).as_str()
        || is_local_base(url, &decode(PHOENIX_URL))
        || is_local_base(url, &decode(LOOPBACK_URL))
}

fn is_local_base(url: &str, base: &str) -> bool {
    url.strip_prefix(base)
        .is_some_and(|rest| rest.is_empty() || rest.starts_with(['/', '?', '#']))
}
