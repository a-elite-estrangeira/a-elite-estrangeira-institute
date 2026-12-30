use tao::dpi::{LogicalPosition, LogicalSize};
use tao::event_loop::EventLoopWindowTarget;
use tao::window::{Window, WindowBuilder};
use wry::{NewWindowResponse, WebView, WebViewBuilder};

#[cfg(target_os = "linux")]
use gtk::prelude::*;
#[cfg(target_os = "linux")]
use tao::platform::unix::WindowExtUnix;
#[cfg(windows)]
use tao::platform::windows::{WindowBuilderExtWindows, WindowExtWindows};
#[cfg(target_os = "linux")]
use wry::WebViewBuilderExtUnix;

use crate::shell::browser_event::BrowserEvent;
use crate::shell::constants::*;
use crate::shell::shell_log::log;
use crate::shell::url_policy::is_local_url;
use crate::shell::browser_profiles::browser_args_with_cdp_offset;
use crate::shell::webviews::with_browser_args;

pub(crate) const OVERLAY_WIDTH: f64 = 364.0;
pub(crate) const OVERLAY_HEIGHT: f64 = 640.0;

pub(crate) struct ExternalOverlay {
    pub(crate) window: Window,
    pub(crate) webview: WebView,
    pub(crate) dragged: bool,
}

fn waiting_html(phoenix_url: &str) -> String {
    format!(
        r#"<!DOCTYPE html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta http-equiv="Content-Security-Policy" content="default-src 'none'; script-src 'unsafe-inline'; style-src 'unsafe-inline'; connect-src {phoenix_url}">
<title>Live overlay</title>
<style>html,body{{margin:0;background:transparent;color:#dbeafe;font-family:sans-serif}}main{{margin:12px;padding:14px 16px;border:1px solid rgba(96,165,250,.55);border-radius:18px;background:rgba(2,6,23,.78)}}p{{margin:0;font-size:12px}}</style>
</head>
<body>
<main><p>Live overlay waiting for the machine</p></main>
<script>
(function(){{
  var target = "{phoenix_url}/overlay.html";
  function poll() {{
    fetch("{phoenix_url}/api/v1/session/state", {{mode: "no-cors", cache: "no-store"}})
      .then(function() {{ window.location.replace(target); }})
      .catch(function() {{ setTimeout(poll, 1000); }});
  }}
  poll();
}})();
</script>
</body>
</html>"#
    )
}

pub(crate) fn anchor_position(main_window: &Window) -> LogicalPosition<f64> {
    let scale = main_window.scale_factor();
    let scale = if scale.is_finite() && scale > 0.0 {
        scale
    } else {
        1.0
    };
    let position = main_window
        .outer_position()
        .unwrap_or(tao::dpi::PhysicalPosition::new(0, 0));
    let size = main_window.outer_size();
    let x = position.x as f64 / scale + size.width as f64 / scale - OVERLAY_WIDTH - 18.0;
    let y = position.y as f64 / scale + 40.0;
    LogicalPosition::new(x.max(0.0), y.max(0.0))
}

pub(crate) fn build_external_overlay(
    target: &EventLoopWindowTarget<BrowserEvent>,
    main_window: &Window,
    proxy: tao::event_loop::EventLoopProxy<BrowserEvent>,
    phoenix_ready: bool,
    request_id: &str,
) -> Option<ExternalOverlay> {
    let builder = WindowBuilder::new()
        .with_title("Live overlay")
        .with_inner_size(LogicalSize::new(OVERLAY_WIDTH, OVERLAY_HEIGHT))
        .with_position(anchor_position(main_window))
        .with_decorations(false)
        .with_transparent(true)
        .with_always_on_top(true)
        .with_resizable(false)
        .with_visible(false);
    #[cfg(windows)]
    let builder = builder
        .with_owner_window(main_window.hwnd())
        .with_skip_taskbar(true)
        .with_no_redirection_bitmap(true);
    let window = match builder.build(target) {
        Ok(window) => window,
        Err(_) => {
            log("error", &decode(EVENT_WEBVIEW_ERROR), request_id);
            return None;
        }
    };
    let phoenix_url = decode(PHOENIX_URL);
    let webview_builder = WebViewBuilder::new()
        .with_transparent(true)
        .with_navigation_handler(|url: String| is_local_url(&url))
        .with_new_window_req_handler(|_, _| NewWindowResponse::Deny)
        .with_ipc_handler(move |request| {
            let body = request.body().trim();
            if body == "overlay_drag"
                || body == "overlay_close"
                || body == "overlay_mission"
                || body == "overlay_split"
                || body == "overlay_rotate"
                || body == "overlay_rotate_stop"
            {
                let _ = proxy.send_event(BrowserEvent::OverlayWindow(body.to_string()));
            }
        });
    let webview_builder = if phoenix_ready {
        webview_builder.with_url(format!("{phoenix_url}/overlay.html"))
    } else {
        webview_builder.with_html(waiting_html(&phoenix_url))
    };
    let webview = build_overlay_webview(with_browser_args(webview_builder, browser_args_with_cdp_offset(5)), &window);
    match webview {
        Ok(webview) => {
            window.set_visible(true);
            Some(ExternalOverlay {
                window,
                webview,
                dragged: false,
            })
        }
        Err(_) => {
            log("error", &decode(EVENT_WEBVIEW_ERROR), request_id);
            None
        }
    }
}

#[cfg(not(target_os = "linux"))]
fn build_overlay_webview(
    builder: WebViewBuilder<'_>,
    window: &Window,
) -> wry::Result<WebView> {
    builder.build(window)
}

#[cfg(target_os = "linux")]
fn build_overlay_webview(
    builder: WebViewBuilder<'_>,
    window: &Window,
) -> wry::Result<WebView> {
    let vbox = window
        .gtk_window()
        .child()
        .expect("gtk vbox")
        .downcast::<gtk::Box>()
        .expect("gtk box");
    builder.build_gtk(&vbox)
}
