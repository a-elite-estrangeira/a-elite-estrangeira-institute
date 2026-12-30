use std::path::PathBuf;
use std::time::{Duration, Instant};

use tao::dpi::{LogicalPosition, LogicalSize};
use tao::event::{Event, StartCause, WindowEvent};
use tao::event_loop::ControlFlow;
use tao::window::{Window, WindowBuilder, WindowId};
use wry::{WebContext, WebView};

use crate::shell::constants::*;
use crate::shell::browser_profiles::mission_core_data_dir;
use crate::shell::embedded_brave::{classify_title, imported_profile_dir, EmbeddedBrave};
use crate::shell::mission_tabs::{
    grid_layout, MissionTabs, TabKind, MAX_EXTERNAL_TABS, MISSION_CORE, MISSION_SESSION,
};
use crate::shell::external_overlay::{anchor_position, ExternalOverlay};
use crate::shell::overlay::{apply_overlay_region, invalidate_overlay_region};
use crate::shell::phoenix_process::stop_phoenix_global;
use crate::shell::shell_log::{js_escape, log};
use crate::shell::webviews::*;

const SCROLL_COALESCE_WINDOW: Duration = Duration::from_millis(32);
const ROTATE_PERIOD: Duration = Duration::from_millis(6_000);
const ROTATE_ANIMATION: Duration = Duration::from_millis(1_400);
const ROTATE_FRAME: Duration = Duration::from_millis(16);
const ROTATE_SWING_PX: f64 = 36.0;

fn next_split_cell(cell: usize) -> usize {
    match cell {
        0 => 1,
        1 => 3,
        3 => 2,
        _ => 0,
    }
}

fn swing_position(from: (f64, f64), to: (f64, f64), progress: f64) -> (f64, f64, f64) {
    let t = progress.clamp(0.0, 1.0);
    if t == 0.0 {
        return (from.0, from.1, 1.0);
    }
    if t == 1.0 {
        return (to.0, to.1, 1.0);
    }
    let back = 1.2;
    let eased = 1.0 + (back + 1.0) * (t - 1.0).powi(3) + back * (t - 1.0).powi(2);
    let dx = to.0 - from.0;
    let dy = to.1 - from.1;
    let length = (dx * dx + dy * dy).sqrt().max(1.0);
    let swing = (std::f64::consts::PI * t).sin() * ROTATE_SWING_PX;
    (
        from.0 + dx * eased - dy / length * swing,
        from.1 + dy * eased + dx / length * swing,
        1.0 - 0.04 * (std::f64::consts::PI * t).sin(),
    )
}

struct SplitRotation {
    enabled: bool,
    cells: [usize; MAX_EXTERNAL_TABS],
    from: [usize; MAX_EXTERNAL_TABS],
    to: [usize; MAX_EXTERNAL_TABS],
    started: Option<Instant>,
    next_at: Option<Instant>,
}

impl SplitRotation {
    fn new() -> Self {
        Self {
            enabled: false,
            cells: [0, 1, 2, 3],
            from: [0, 1, 2, 3],
            to: [0, 1, 2, 3],
            started: None,
            next_at: None,
        }
    }

    fn deadline(&self) -> Option<Instant> {
        if !self.enabled {
            return None;
        }
        match self.started {
            Some(_) => Some(Instant::now() + ROTATE_FRAME),
            None => self.next_at,
        }
    }

    fn reset(&mut self) {
        self.enabled = false;
        self.cells = [0, 1, 2, 3];
        self.from = self.cells;
        self.to = self.cells;
        self.started = None;
        self.next_at = None;
    }

    fn stop(&mut self) {
        if self.started.is_some() {
            self.cells = self.to;
        }
        self.enabled = false;
        self.from = self.cells;
        self.to = self.cells;
        self.started = None;
        self.next_at = None;
    }
}

struct ScrollCoalescer {
    pending_delta: f64,
    flush_at: Option<Instant>,
}

impl ScrollCoalescer {
    fn new() -> Self {
        Self {
            pending_delta: 0.0,
            flush_at: None,
        }
    }

    fn add(&mut self, delta: f64, now: Instant) {
        if !delta.is_finite() {
            return;
        }
        if self.flush_at.is_none() {
            self.flush_at = Some(now + SCROLL_COALESCE_WINDOW);
        }
        self.pending_delta += delta;
    }

    fn deadline(&self) -> Option<Instant> {
        self.flush_at
    }

    fn take_due(&mut self, now: Instant) -> Option<f64> {
        match self.flush_at {
            Some(deadline) if now >= deadline => {
                self.flush_at = None;
                Some(std::mem::take(&mut self.pending_delta))
            }
            _ => None,
        }
    }
}

fn apply_stored_overlay(
    main_webview: Option<&WebView>,
    internal: &Option<WebView>,
    telegram: &Option<(WebView, WebContext)>,
    linkedin: &Option<(WebView, WebContext)>,
    scale_factor: f64,
    rects: &[(f64, f64, f64, f64)],
    force: bool,
) {
    if force {
        invalidate_overlay_region();
    }
    let mut child_webviews: Vec<&WebView> = Vec::new();
    if let Some(webview) = internal {
        child_webviews.push(webview);
    }
    if let Some((webview, _)) = telegram {
        child_webviews.push(webview);
    }
    if let Some((webview, _)) = linkedin {
        child_webviews.push(webview);
    }
    apply_overlay_region(main_webview, &child_webviews, scale_factor, rects);
}

fn apply_linkedin_session_state(main_webview: Option<&WebView>, state: &str) {
    let (label, action) = match state {
        "active" => (
            "Session active",
            "Original Brave Personal profile is signed in inside Career Control. No credential was read or exported.",
        ),
        "expired" => (
            "Session expired",
            "Sign in manually in Brave Personal. Checkpoint and 2FA stay manual.",
        ),
        _ => (
            "Session unknown",
            "Import Brave Personal, then open Career Control. The session stays in the original profile.",
        ),
    };
    if let Some(webview) = main_webview {
        let js = format!(
            "(function(){{var box=document.getElementById('career-session');if(!box)return;box.dataset.sessionState='{}';var label=document.getElementById('career-session-label');if(label)label.textContent='{}';var action=document.getElementById('career-session-action');if(action)action.textContent='{}';var checked=document.getElementById('career-session-checked');if(checked)checked.textContent=new Date().toLocaleTimeString([],{{hour:'2-digit',minute:'2-digit',second:'2-digit'}});}})();",
            js_escape(state),
            js_escape(label),
            js_escape(action)
        );
        let _ = webview.evaluate_script(&js);
    }
}

fn mission_context(context: &mut Option<WebContext>) -> &mut WebContext {
    context.get_or_insert_with(|| {
        let data_dir = mission_core_data_dir();
        let _ = std::fs::create_dir_all(&data_dir);
        WebContext::new(Some(data_dir))
    })
}

fn split_cells(
    count: usize,
    target: &tao::event_loop::EventLoopWindowTarget<BrowserEvent>,
) -> Option<(Vec<crate::shell::mission_tabs::GridCell>, f64, f64)> {
    let monitor = target.primary_monitor()?;
    let scale = monitor.scale_factor();
    let size = monitor.size();
    let origin = monitor.position();
    let cells = grid_layout(
        count,
        size.width as f64 / scale,
        size.height as f64 / scale,
        0.0,
    );
    if cells.len() != count {
        return None;
    }
    Some((cells, origin.x as f64 / scale, origin.y as f64 / scale))
}

fn place_external_window(
    window: &Window,
    cell: &crate::shell::mission_tabs::GridCell,
    origin_x: f64,
    origin_y: f64,
    x: f64,
    y: f64,
    scale: f64,
) {
    let width = cell.width * scale;
    let height = cell.height * scale;
    window.set_outer_position(LogicalPosition::new(
        origin_x + x + (cell.width - width) / 2.0,
        origin_y + y + (cell.height - height) / 2.0,
    ));
    window.set_inner_size(LogicalSize::new(width, height));
    window.set_visible(true);
}

fn layout_external_windows(
    external_tabs: &[Option<(Window, WebView, String)>; MAX_EXTERNAL_TABS],
    target: &tao::event_loop::EventLoopWindowTarget<BrowserEvent>,
    rotation: &SplitRotation,
) {
    let open_count = external_tabs.iter().filter(|tab| tab.is_some()).count();
    if open_count < 2 {
        return;
    }
    let Some((cells, origin_x, origin_y)) = split_cells(open_count, target) else {
        return;
    };
    if open_count == MAX_EXTERNAL_TABS {
        for (slot, tab) in external_tabs.iter().enumerate() {
            if let Some((window, _, _)) = tab {
                let cell = &cells[rotation.cells[slot]];
                window.set_decorations(false);
                window.set_resizable(false);
                window.set_maximized(false);
                place_external_window(window, cell, origin_x, origin_y, cell.x, cell.y, 1.0);
            }
        }
        return;
    }
    for ((window, _, _), cell) in external_tabs.iter().flatten().zip(cells.iter()) {
        window.set_decorations(false);
        window.set_resizable(false);
        window.set_maximized(false);
        place_external_window(window, cell, origin_x, origin_y, cell.x, cell.y, 1.0);
    }
}

fn advance_split_rotation(
    rotation: &mut SplitRotation,
    external_tabs: &[Option<(Window, WebView, String)>; MAX_EXTERNAL_TABS],
    target: &tao::event_loop::EventLoopWindowTarget<BrowserEvent>,
    now: Instant,
) {
    if !rotation.enabled || external_tabs.iter().any(|tab| tab.is_none()) {
        return;
    }
    if rotation.started.is_none() {
        match rotation.next_at {
            Some(next_at) if now >= next_at => {
                rotation.from = rotation.cells;
                rotation.to = rotation.cells.map(next_split_cell);
                rotation.started = Some(now);
                rotation.next_at = None;
            }
            _ => return,
        }
    }
    let Some(started) = rotation.started else {
        return;
    };
    let progress = now.duration_since(started).as_secs_f64() / ROTATE_ANIMATION.as_secs_f64();
    let Some((cells, origin_x, origin_y)) = split_cells(MAX_EXTERNAL_TABS, target) else {
        return;
    };
    if progress >= 1.0 {
        rotation.cells = rotation.to;
        rotation.from = rotation.cells;
        rotation.started = None;
        rotation.next_at = Some(now + ROTATE_PERIOD);
        layout_external_windows(external_tabs, target, rotation);
        return;
    }
    for (slot, tab) in external_tabs.iter().enumerate() {
        if let Some((window, _, _)) = tab {
            let from = &cells[rotation.from[slot]];
            let to = &cells[rotation.to[slot]];
            let (x, y, scale) = swing_position((from.x, from.y), (to.x, to.y), progress);
            place_external_window(window, to, origin_x, origin_y, x, y, scale);
        }
    }
}

pub(crate) fn run(
    event_loop: tao::event_loop::EventLoop<BrowserEvent>,
    request_id: String,
    main_id: WindowId,
    main_window: Window,
    main_webview: WebView,
    main_context: WebContext,
    main_dir: PathBuf,
    overlay: Option<ExternalOverlay>,
) {
    let mut external_tabs: [Option<(Window, WebView, String)>; MAX_EXTERNAL_TABS] =
        std::array::from_fn(|_| None);
    let mut mission_tabs = MissionTabs::default();
    let mut mission_core: Option<WebContext> = None;
    let mut internal: Option<WebView> = None;
    let mut internal_url: Option<String> = None;
    let mut telegram: Option<(WebView, WebContext)> = None;
    let mut linkedin: Option<(WebView, WebContext)> = None;
    let mut embedded_brave: Option<EmbeddedBrave> = None;
    let browser_dir = browser_profile_dir(&request_id);
    let browser_proxy = event_loop.create_proxy();
    let mut main_webview = Some(main_webview);
    let mut main_context = Some(main_context);
    let main_window = main_window;
    let mut scroll = ScrollCoalescer::new();
    let mut split_rotation = SplitRotation::new();
    let mut overlay_rects: Vec<(f64, f64, f64, f64)> = Vec::new();
    let mut internal_visible = false;
    let mut telegram_visible = false;
    let mut linkedin_visible = false;
    let mut linkedin_session_state = "unknown".to_string();
    let mut overlay = overlay;
    let overlay_id = overlay.as_ref().map(|overlay| overlay.window.id());
    event_loop.run(move |event, target, control_flow| {
        *control_flow = ControlFlow::Wait;
        match event {
            Event::UserEvent(BrowserEvent::Open(url)) => {
                let _ = browser_proxy.send_event(BrowserEvent::OpenTab {
                    tab: "external-1".to_string(),
                    url,
                });
            }
            Event::UserEvent(BrowserEvent::OpenTab { tab, url }) => {
                log("info", &decode(EVENT_BROWSER_URL_OPENED), &request_id);
                let slot = tab
                    .strip_prefix("external-")
                    .and_then(|slot| slot.parse::<usize>().ok())
                    .filter(|slot| (1..=MAX_EXTERNAL_TABS).contains(slot));
                if let Some(slot) = slot {
                    if let Some((window, webview, tab_url)) = &mut external_tabs[slot - 1] {
                        window.set_decorations(false);
                        window.set_resizable(false);
                        window.set_visible(true);
                        let _ = webview.load_url(&url);
                        *tab_url = url.clone();
                        let _ = mission_tabs.open(
                            &tab,
                            TabKind::External,
                            &url,
                            MISSION_CORE,
                            MISSION_SESSION,
                        );
                    } else if let Ok(window) = WindowBuilder::new()
                        .with_title(&decode(BROWSER_TITLE))
                        .with_inner_size(LogicalSize::new(BROWSER_WIDTH, BROWSER_HEIGHT))
                        .with_decorations(false)
                        .with_resizable(false)
                        .with_maximized(false)
                        .build(target)
                    {
                        let identity = default_profile();
                        let context = mission_context(&mut mission_core);
                        match build_browser_webview(
                            &window,
                            &url,
                            &request_id,
                            browser_proxy.clone(),
                            &identity,
                            context,
                        ) {
                            Ok(webview) => {
                                let _ = mission_tabs.open(
                                    &tab,
                                    TabKind::External,
                                    &url,
                                    MISSION_CORE,
                                    MISSION_SESSION,
                                );
                                external_tabs[slot - 1] = Some((window, webview, url));
                                layout_external_windows(&external_tabs, target, &split_rotation);
                            }
                            Err(_) => {
                                log(
                                    "error",
                                    &decode(EVENT_BROWSER_WEBVIEW_ERROR),
                                    &request_id,
                                );
                            }
                        }
                    }
                }
            }

            Event::UserEvent(BrowserEvent::ApplyCookies(payload)) => {
                if let Some(webview) = &internal {
                    for line in payload.lines().take(100) {
                        let f: Vec<&str> = line.split('\t').collect();
                        if f.len() < 8 { continue; }
                        if f[2] != "muse.ai" && f[2] != ".muse.ai" { continue; }
                        let mut b = cookie::Cookie::build((f[0].to_string(), f[1].to_string())).domain(f[2].to_string()).path(f[3].to_string()).secure(true).http_only(f[5] == "1");
                        if let Ok(exp) = f[7].parse::<f64>() { if let Ok(t) = cookie::time::OffsetDateTime::from_unix_timestamp(exp as i64) { b = b.expires(t); } }
                        let _ = webview.set_cookie(&b.build());
                    }
                    let _ = webview.load_url("https://muse.ai");
                }
            }
            Event::UserEvent(BrowserEvent::Internal {
                url,
                visible,
                x,
                y,
                width,
                height,
            }) => {
                let bounds = internal_bounds(x, y, width, height);
                let mut child_changed = false;
                if let Some(webview) = &internal {
                    let _ = webview.set_bounds(bounds);
                    let _ = webview.set_visible(visible);
                    if internal_visible != visible {
                        internal_visible = visible;
                        child_changed = true;
                    }
                    if visible && internal_url.as_deref() != Some(url.as_str()) {
                        let _ = webview.load_url(&url);
                        internal_url = Some(url.clone());
                    }
                } else if visible {
                    let context = mission_context(&mut mission_core);
                    match build_internal_webview(
                        &main_window,
                        &url,
                        bounds,
                        &request_id,
                        browser_proxy.clone(),
                        context,
                    ) {
                        Ok(webview) => {
                            let _ = mission_tabs.open(
                                "internal",
                                TabKind::Internal,
                                &url,
                                MISSION_CORE,
                                MISSION_SESSION,
                            );
                            internal_url = Some(url.clone());
                            internal = Some(webview);
                            internal_visible = true;
                            child_changed = true;
                        }
                        Err(error) => {
                            eprintln!("internal webview error: {}", error);
                            log("error", &decode(EVENT_BROWSER_WEBVIEW_ERROR), &request_id);
                        }
                    }
                }
                if child_changed {
                    apply_stored_overlay(
                        main_webview.as_ref(),
                        &internal,
                        &telegram,
                        &linkedin,
                        main_window.scale_factor(),
                        &overlay_rects,
                        true,
                    );
                }
            }
            Event::UserEvent(BrowserEvent::Telegram {
                visible,
                x,
                y,
                width,
                height,
            }) => {
                let bounds = internal_bounds(x, y, width, height);
                let mut child_changed = false;
                if let Some((webview, _)) = &telegram {
                    let _ = webview.set_bounds(bounds);
                    let _ = webview.set_visible(visible);
                    if telegram_visible != visible {
                        telegram_visible = visible;
                        child_changed = true;
                    }
                } else if visible {
                    match build_telegram_webview(&main_window, bounds, &request_id, browser_proxy.clone()) {
                        Ok((webview, context)) => {
                            telegram = Some((webview, context));
                            telegram_visible = true;
                            child_changed = true;
                        }
                        Err(error) => {
                            eprintln!("telegram webview error: {}", error);
                            log("error", &decode(EVENT_BROWSER_WEBVIEW_ERROR), &request_id);
                        }
                    }
                }
                if child_changed {
                    apply_stored_overlay(
                        main_webview.as_ref(),
                        &internal,
                        &telegram,
                        &linkedin,
                        main_window.scale_factor(),
                        &overlay_rects,
                        true,
                    );
                }
            }
            Event::UserEvent(BrowserEvent::LinkedIn {
                visible,
                x,
                y,
                width,
                height,
            }) => {
                let bounds = internal_bounds(x, y, width, height);
                let mut child_changed = false;
                if let Some(profile_dir) = imported_profile_dir() {
                    if visible {
                        drop(linkedin.take());
                        linkedin_visible = false;
                        let alive = embedded_brave
                            .as_ref()
                            .is_some_and(|embedded| embedded.is_alive());
                        if alive {
                            if let Some(embedded) = &embedded_brave {
                                embedded.position(&main_window, bounds);
                                let state = classify_title(&embedded.title()).to_string();
                                if state != linkedin_session_state {
                                    linkedin_session_state = state;
                                }
                                apply_linkedin_session_state(
                                    main_webview.as_ref(),
                                    &linkedin_session_state,
                                );
                            }
                        } else {
                            match EmbeddedBrave::show(
                                &main_window,
                                bounds,
                                &profile_dir,
                                browser_proxy.clone(),
                            ) {
                                Ok(embedded) => {
                                    embedded_brave = Some(embedded);
                                }
                                Err(error) => {
                                    eprintln!("embedded brave error: {}", error);
                                    log(
                                        "error",
                                        &decode(EVENT_BROWSER_WEBVIEW_ERROR),
                                        &request_id,
                                    );
                                }
                            }
                        }
                    } else if let Some(embedded) = &embedded_brave {
                        embedded.hide();
                    }
                    if linkedin_visible != visible {
                        linkedin_visible = visible;
                        child_changed = true;
                    }
                } else if let Some((webview, _)) = &linkedin {
                    let _ = webview.set_bounds(bounds);
                    let _ = webview.set_visible(visible);
                    if visible {
                        apply_linkedin_session_state(
                            main_webview.as_ref(),
                            &linkedin_session_state,
                        );
                    }
                    if linkedin_visible != visible {
                        linkedin_visible = visible;
                        child_changed = true;
                    }
                } else if visible {
                    match build_linkedin_webview(&main_window, bounds, &request_id, browser_proxy.clone()) {
                        Ok((webview, context)) => {
                            linkedin = Some((webview, context));
                            linkedin_visible = true;
                            child_changed = true;
                        }
                        Err(error) => {
                            eprintln!("linkedin webview error: {}", error);
                            log("error", &decode(EVENT_BROWSER_WEBVIEW_ERROR), &request_id);
                        }
                    }
                }
                if child_changed {
                    apply_stored_overlay(
                        main_webview.as_ref(),
                        &internal,
                        &telegram,
                        &linkedin,
                        main_window.scale_factor(),
                        &overlay_rects,
                        true,
                    );
                }
            }
            Event::UserEvent(BrowserEvent::LinkedInSession(state)) => {
                linkedin_session_state = state;
                apply_linkedin_session_state(main_webview.as_ref(), &linkedin_session_state);
            }
            Event::UserEvent(BrowserEvent::InternalScroll(delta)) => {
                scroll.add(delta, Instant::now());
            }
            Event::NewEvents(StartCause::ResumeTimeReached { .. }) => {
                advance_split_rotation(
                    &mut split_rotation,
                    &external_tabs,
                    target,
                    Instant::now(),
                );
                if let Some(delta) = scroll.take_due(Instant::now()) {
                    if delta != 0.0 {
                        if let Some(webview) = &main_webview {
                            let js = format!("window.scrollBy(0, {});", delta);
                            let _ = webview.evaluate_script(&js);
                        }
                    }
                }
            }
            Event::UserEvent(BrowserEvent::OverlayRegion(rects)) => {
                overlay_rects = rects;
                apply_stored_overlay(
                    main_webview.as_ref(),
                    &internal,
                    &telegram,
                    &linkedin,
                    main_window.scale_factor(),
                    &overlay_rects,
                    false,
                );
            }
            Event::UserEvent(BrowserEvent::MonitorSend(text)) => {
                log("info", &decode(EVENT_MONITOR_SEND), &request_id);
                let js = decode(MONITOR_SEND_JS).replace("{}", &js_escape(&text));
                if let Some(webview) = &internal {
                    let _ = webview.evaluate_script(&js);
                } else if let Some((_, webview, _)) =
                    external_tabs.iter().flatten().last()
                {
                    let _ = webview.evaluate_script(&js);
                }
            }
            Event::UserEvent(BrowserEvent::MissionRelay { tab, text }) => {
                log("info", &decode(EVENT_MONITOR_SEND), &request_id);
                let js = decode(MONITOR_SEND_JS).replace("{}", &js_escape(&text));
                let registered = mission_tabs.tabs().iter().any(|known| known.id == tab);
                if !registered {
                    log("warning", &decode(EVENT_MONITOR_RESPONSE_REJECTED), &request_id);
                } else if tab == "internal" {
                    if let Some(webview) = &internal {
                        let _ = webview.evaluate_script(&js);
                    }
                } else if let Some(slot) = tab
                    .strip_prefix("external-")
                    .and_then(|slot| slot.parse::<usize>().ok())
                    .filter(|slot| (1..=MAX_EXTERNAL_TABS).contains(slot))
                {
                    if let Some((window, webview, _)) = &external_tabs[slot - 1] {
                        window.set_visible(true);
                        let _ = webview.evaluate_script(&js);
                    }
                }
            }
            Event::UserEvent(BrowserEvent::MonitorType(text)) => { let js = format!("window.__museMonitorType && window.__museMonitorType(\"{}\")", js_escape(&text)); if let Some(webview) = &internal { let _ = webview.evaluate_script(&js); } else if let Some((_, webview, _)) = external_tabs.iter().flatten().last() { let _ = webview.evaluate_script(&js); } }
            Event::UserEvent(BrowserEvent::MissionCloseTab(tab)) => {
                let _ = mission_tabs.close(&tab);
                if tab == "internal" {
                    if let Some(webview) = &internal {
                        let _ = webview.set_visible(false);
                    }
                    internal_visible = false;
                } else if let Some(slot) = tab
                    .strip_prefix("external-")
                    .and_then(|slot| slot.parse::<usize>().ok())
                    .filter(|slot| (1..=MAX_EXTERNAL_TABS).contains(slot))
                {
                    if let Some((window, webview, _)) = external_tabs[slot - 1].take() {
                        window.set_visible(false);
                        drop(webview);
                        drop(window);
                        layout_external_windows(&external_tabs, target, &split_rotation);
                    }
                }
            }
            Event::UserEvent(BrowserEvent::MonitorTyped(text)) => { if let Some(webview) = &main_webview { let js = format!("window.__askAiType && window.__askAiType(\"{}\")", js_escape(&text)); let _ = webview.evaluate_script(&js); } }
            Event::UserEvent(BrowserEvent::MonitorResponse(text)) => {
                log("info", &decode(EVENT_MONITOR_RESPONSE), &request_id);
                if let Some(webview) = &main_webview {
                    let js = decode(MONITOR_RESPONSE_JS).replace("{}", &js_escape(&text));
                    let _ = webview.evaluate_script(&js);
                }
            }
            Event::UserEvent(BrowserEvent::TelegramSend(text)) => { let js = format!("window.__telegramCloneSend && window.__telegramCloneSend(\"{}\")", js_escape(&text)); if let Some((webview, _)) = &telegram { let _ = webview.evaluate_script(&js); } }
            Event::UserEvent(BrowserEvent::TelegramType(text)) => { let js = format!("window.__telegramCloneType && window.__telegramCloneType(\"{}\")", js_escape(&text)); if let Some((webview, _)) = &telegram { let _ = webview.evaluate_script(&js); } }
            Event::UserEvent(BrowserEvent::TelegramTyped(text)) => { if let Some(webview) = &main_webview { let js = format!("window.__askAiTelegramType && window.__askAiTelegramType(\"{}\")", js_escape(&text)); let _ = webview.evaluate_script(&js); } }
            Event::UserEvent(BrowserEvent::TelegramResponse(text)) => { if let Some(webview) = &main_webview { let js = format!("window.__instituteTelegramResponse && window.__instituteTelegramResponse(\"{}\")", js_escape(&text)); let _ = webview.evaluate_script(&js); } }
            Event::UserEvent(BrowserEvent::OverlayWindow(action)) => {
                if let Some(overlay) = &mut overlay {
                    match action.as_str() {
                        "overlay_drag" => {
                            overlay.dragged = true;
                            let _ = overlay.window.drag_window();
                        }
                        "overlay_close" => overlay.window.set_visible(false),
                        "overlay_mission" => {
                            if let Some(webview) = &main_webview {
                                let _ = webview.evaluate_script(
                                    "window.location.assign('/illuminati-mission-control')",
                                );
                            }
                            main_window.set_focus();
                        }
                        "overlay_split" => {
                            split_rotation.reset();
                            for slot in 1..=MAX_EXTERNAL_TABS {
                                match &external_tabs[slot - 1] {
                                    Some((window, _, _)) => {
                                        window.set_decorations(false);
                                        window.set_resizable(false);
                                        window.set_visible(true);
                                    }
                                    None => {
                                        let _ =
                                            browser_proxy.send_event(BrowserEvent::OpenTab {
                                                tab: format!("external-{slot}"),
                                                url: "https://muse.ai".to_string(),
                                            });
                                    }
                                }
                            }
                            layout_external_windows(&external_tabs, target, &split_rotation);
                        }
                        "overlay_rotate" => {
                            if split_rotation.enabled {
                                split_rotation.stop();
                                layout_external_windows(
                                    &external_tabs,
                                    target,
                                    &split_rotation,
                                );
                            } else {
                                for slot in 1..=MAX_EXTERNAL_TABS {
                                    match &external_tabs[slot - 1] {
                                        Some((window, _, _)) => {
                                            window.set_decorations(false);
                                            window.set_resizable(false);
                                            window.set_visible(true);
                                        }
                                        None => {
                                            let _ = browser_proxy.send_event(
                                                BrowserEvent::OpenTab {
                                                    tab: format!("external-{slot}"),
                                                    url: "https://muse.ai".to_string(),
                                                },
                                            );
                                        }
                                    }
                                }
                                layout_external_windows(
                                    &external_tabs,
                                    target,
                                    &split_rotation,
                                );
                                split_rotation.enabled = true;
                                split_rotation.next_at =
                                    Some(Instant::now() + Duration::from_millis(600));
                            }
                        }
                        "overlay_rotate_stop" => {
                            split_rotation.stop();
                            layout_external_windows(&external_tabs, target, &split_rotation);
                        }
                        "overlay_show" => {
                            if !overlay.dragged {
                                overlay
                                    .window
                                    .set_outer_position(anchor_position(&main_window));
                            }
                            overlay.window.set_visible(true);
                            overlay.window.set_always_on_top(true);
                        }
                        _ => {}
                    }
                }
            }
            Event::WindowEvent {
                event: WindowEvent::Moved(_) | WindowEvent::Resized(_),
                window_id,
                ..
            } if window_id == main_id => {
                if let Some(overlay) = &overlay {
                    if !overlay.dragged {
                        overlay
                            .window
                            .set_outer_position(anchor_position(&main_window));
                    }
                }
            }
            Event::WindowEvent {
                event: WindowEvent::CloseRequested,
                window_id,
                ..
            } => {
                if window_id == main_id {
                    log("info", &decode(EVENT_CLOSED), &request_id);
                    stop_phoenix_global(&request_id);
                    drop(internal.take());
                    drop(telegram.take());
                    if let Some(embedded) = embedded_brave.take() {
                        embedded.close();
                    }
                    drop(linkedin.take());
                    for tab in external_tabs.iter_mut() {
                        drop(tab.take());
                    }
                    drop(internal.take());
                    drop(mission_core.take());
                    drop(overlay.take());
                    drop(main_webview.take());
                    drop(main_context.take());
                    remove_profile(&browser_dir);
                    remove_profile(&main_dir);
                    *control_flow = ControlFlow::Exit;
                } else if Some(window_id) == overlay_id {
                    if let Some(overlay) = &overlay {
                        overlay.window.set_visible(false);
                    }
                } else {
                    for (window, _, _) in external_tabs.iter().flatten() {
                        if window.id() == window_id {
                            window.set_visible(false);
                        }
                    }
                }
            }
            _ => {}
        }
        if !matches!(*control_flow, ControlFlow::Exit) {
            let deadline = [scroll.deadline(), split_rotation.deadline()]
                .into_iter()
                .flatten()
                .min();
            *control_flow = match deadline {
                Some(deadline) => ControlFlow::WaitUntil(deadline),
                None => ControlFlow::Wait,
            };
        }
    });
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn coalesced_flush_preserves_total_delta() {
        let start = Instant::now();
        let mut scroll = ScrollCoalescer::new();
        let deltas = [120.0, 120.0, -40.5, 33.25, 120.0];
        for (index, delta) in deltas.iter().enumerate() {
            scroll.add(*delta, start + Duration::from_millis(6 * index as u64));
        }
        assert_eq!(scroll.take_due(start + Duration::from_millis(31)), None);
        assert_eq!(
            scroll.take_due(start + SCROLL_COALESCE_WINDOW),
            Some(deltas.iter().sum())
        );
        assert_eq!(scroll.deadline(), None);
        assert_eq!(scroll.take_due(start + Duration::from_secs(1)), None);

        let later = start + Duration::from_secs(2);
        scroll.add(80.0, later);
        scroll.add(80.0, later + Duration::from_millis(20));
        assert_eq!(
            scroll.take_due(later + SCROLL_COALESCE_WINDOW),
            Some(160.0)
        );
    }

    #[test]
    fn overlay_cache_can_be_dropped_when_a_child_changes() {
        crate::shell::overlay::invalidate_overlay_region();
        crate::shell::overlay::invalidate_overlay_region();

        let overlay = include_str!("overlay.rs").to_lowercase();
        assert!(overlay.contains(concat!("inval", "idate_overlay_region")));
        assert!(
            overlay.contains("setwindowrgn(main_hwnd, std::ptr::null_mut()"),
            "empty overlay region must clear the window region"
        );
    }

    #[test]
    fn split_rotation_walks_the_four_corners_clockwise() {
        assert_eq!(next_split_cell(0), 1);
        assert_eq!(next_split_cell(1), 3);
        assert_eq!(next_split_cell(3), 2);
        assert_eq!(next_split_cell(2), 0);
        let mut cells = [0, 1, 2, 3];
        for _ in 0..4 {
            cells = cells.map(next_split_cell);
        }
        assert_eq!(cells, [0, 1, 2, 3]);
    }

    #[test]
    fn swing_arcs_inward_and_settles_on_the_next_corner() {
        let start = swing_position((0.0, 0.0), (683.0, 0.0), 0.0);
        assert_eq!(start, (0.0, 0.0, 1.0));
        let middle = swing_position((0.0, 0.0), (683.0, 0.0), 0.5);
        assert!(middle.1 > 30.0, "top edge swings toward the center");
        assert!(middle.2 < 1.0, "window breathes smaller mid-swing");
        let end = swing_position((0.0, 0.0), (683.0, 0.0), 1.0);
        assert_eq!(end, (683.0, 0.0, 1.0));
        let down = swing_position((683.0, 0.0), (683.0, 384.0), 0.5);
        assert!(down.0 < 683.0, "right edge swings toward the center");
    }

    #[test]
    fn non_finite_delta_never_poisons_the_sum() {
        let start = Instant::now();
        let mut scroll = ScrollCoalescer::new();
        scroll.add(f64::NAN, start);
        scroll.add(f64::INFINITY, start);
        assert_eq!(scroll.deadline(), None);
        scroll.add(50.0, start);
        assert_eq!(
            scroll.take_due(start + SCROLL_COALESCE_WINDOW),
            Some(50.0)
        );
    }
}
