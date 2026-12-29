use tao::dpi::{LogicalPosition, LogicalSize};
use tao::window::{Icon, WindowBuilder};
use wry::WebViewBuilder;
#[cfg(windows)]
use wry::WebViewBuilderExtWindows;
use wry::Rect;

pub(crate) use crate::shell::browser_event::BrowserEvent;
pub(crate) use crate::shell::browser_profiles::{
    browser_args, browser_profile_dir, default_profile, profile_base_dir, profile_dir,
    remove_profile,
    EVENT_BROWSER_WEBVIEW_ERROR, EVENT_MONITOR_RESPONSE,
    EVENT_MONITOR_SEND, HTTPS_PREFIX, HTTP_PREFIX, MONITOR_RESPONSE_JS, MONITOR_SEND_JS,
    MONITOR_SEND_PREFIX,
};
#[cfg(test)]
pub(crate) use crate::shell::browser_profiles::BROWSER_ARGS;
pub(crate) use crate::shell::url_policy::{browser_url, is_local_url};
pub(crate) use crate::shell::browser_webview::build_browser_webview;
pub(crate) use crate::shell::internal_webview::build_internal_webview;
pub(crate) use crate::shell::linkedin_webview::{
    build_linkedin_webview, linkedin_navigation_allowed,
    LINKEDIN_SESSION_JS, LINKEDIN_URL,
};
pub(crate) use crate::shell::telegram_webview::{
    build_telegram_webview, telegram_navigation_allowed, TELEGRAM_URL,
};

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
