use std::path::{Path, PathBuf};
use std::time::Duration;
use wry::ProxyConfig;
use crate::shell::constants::*;
use crate::shell::scripts::*;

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

pub(crate) fn browser_args_with_cdp_offset(offset: u16) -> String {
    with_cdp_args(decode(BROWSER_ARGS), offset)
}

fn with_cdp_args(base: String, offset: u16) -> String {
    match std::env::var("CDP_PORT") {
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

pub(crate) struct BrowserIdentity {
    pub(crate) user_agent: String,
    pub(crate) timezone: String,
    pub(crate) language: String,
    pub(crate) webgl_vendor: String,
    pub(crate) webgl_renderer: String,
    pub(crate) audio_sample_rate: u32,
    pub(crate) canvas_step: u32,
}

pub(crate) struct BrowserProfile {
    pub(crate) name: &'static str,
    pub(crate) proxy: Option<ProxyConfig>,
    pub(crate) identity: BrowserIdentity,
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

pub(crate) fn timezone_script(identity: &BrowserIdentity) -> String {
    decode(TIMEZONE_TEMPLATE).replace("__TIMEZONE__", &identity.timezone)
}

pub(crate) fn webgl_script(identity: &BrowserIdentity) -> String {
    let script = decode(WEBGL_TEMPLATE).replace("__WEBGL_VENDOR__", &identity.webgl_vendor);
    script.replace("__WEBGL_RENDERER__", &identity.webgl_renderer)
}

pub(crate) fn audio_script(identity: &BrowserIdentity) -> String {
    decode(AUDIO_TEMPLATE).replace("__AUDIO_RATE__", &identity.audio_sample_rate.to_string())
}

pub(crate) fn language_script(identity: &BrowserIdentity) -> String {
    decode(LANGUAGE_TEMPLATE).replace("__LANGUAGE__", &identity.language)
}

pub(crate) fn canvas_script(identity: &BrowserIdentity) -> String {
    decode(CANVAS_TEMPLATE).replace("__CANVAS_STEP__", &identity.canvas_step.to_string())
}

pub(crate) fn default_profile() -> BrowserProfile {
    BrowserProfile {
        name: "default",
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

pub(crate) const MISSION_CORE_PROFILE_DIR: &str = "internal";

pub(crate) fn mission_core_data_dir() -> PathBuf {
    profile_data_dir(MISSION_CORE_PROFILE_DIR)
}

pub(crate) fn profile_data_dir(name: &str) -> PathBuf {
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

pub(crate) fn profile_browser_args(language: &str, proxy: &Option<ProxyConfig>) -> String {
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
