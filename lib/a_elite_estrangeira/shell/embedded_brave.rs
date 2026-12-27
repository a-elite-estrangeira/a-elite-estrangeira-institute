use std::path::PathBuf;
use tao::window::Window;
use wry::Rect;

use crate::shell::webviews::BrowserEvent;
use crate::shell::webviews::profile_base_dir_pub;

pub(crate) fn classify_title(title: &str) -> &'static str {
    let lower = title.to_lowercase();
    if !lower.contains("linkedin") {
        return "unknown";
    }
    if lower.contains("login") || lower.contains("sign in") {
        "expired"
    } else if lower.contains("feed | linkedin") || lower.contains("| linkedin") {
        "active"
    } else {
        "unknown"
    }
}

pub(crate) fn imported_profile_dir() -> Option<String> {
    let exe_dir = std::env::current_exe()
        .ok()
        .and_then(|path| path.parent().map(|dir| dir.to_path_buf()))
        .unwrap_or_else(|| PathBuf::from("."));
    let base = profile_base_dir_pub(&exe_dir);
    let metadata = base
        .join("browser-data")
        .join("imported")
        .join("brave-personal")
        .join("import.json");
    let content = std::fs::read_to_string(metadata).ok()?;
    let marker = "\"profile_dir\"";
    let start = content.find(marker)? + marker.len();
    let rest = &content[start..];
    let first_quote = rest.find('"')? + 1;
    let rest = &rest[first_quote..];
    let end = rest.find('"')?;
    let dir = &rest[..end];
    if dir == "Default" || dir.starts_with("Profile ") {
        Some(dir.to_string())
    } else {
        None
    }
}

#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Clone, Copy)]
pub(crate) struct SurfaceState {
    hwnd: Option<isize>,
    desired_visible: bool,
    closed: bool,
    failed: bool,
    bounds: (f64, f64, f64, f64),
}

#[cfg_attr(not(windows), allow(dead_code))]
impl SurfaceState {
    fn pending(bounds: (f64, f64, f64, f64)) -> Self {
        Self {
            hwnd: None,
            desired_visible: true,
            closed: false,
            failed: false,
            bounds,
        }
    }

    fn is_alive(&self, window_alive: bool) -> bool {
        !self.closed && !self.failed && (self.hwnd.is_none() || window_alive)
    }

    fn request_position(&mut self, bounds: (f64, f64, f64, f64)) -> Option<isize> {
        self.bounds = bounds;
        self.desired_visible = true;
        if self.closed || self.failed {
            None
        } else {
            self.hwnd
        }
    }

    fn found(&mut self, hwnd: isize) -> bool {
        if self.closed {
            return false;
        }
        self.hwnd = Some(hwnd);
        self.desired_visible
    }

    fn mark_failed(&mut self) {
        if !self.closed {
            self.failed = true;
        }
    }
}

#[cfg_attr(not(windows), allow(dead_code))]
#[derive(Clone, Copy, Default)]
struct InsetsCache {
    scale_bits: Option<u64>,
    insets: Option<(i32, i32, i32, i32)>,
}

#[cfg_attr(not(windows), allow(dead_code))]
impl InsetsCache {
    fn get(&self, scale: f64) -> Option<(i32, i32, i32, i32)> {
        if self.scale_bits == Some(scale.to_bits()) {
            self.insets
        } else {
            None
        }
    }

    fn store(&mut self, scale: f64, insets: (i32, i32, i32, i32)) {
        self.scale_bits = Some(scale.to_bits());
        self.insets = Some(insets);
    }

    fn invalidate(&mut self) {
        self.scale_bits = None;
        self.insets = None;
    }
}

#[cfg(windows)]
mod windows_impl {
    use super::*;
    use std::collections::HashSet;
    use std::ffi::c_void;
    use std::sync::{Arc, Mutex};
    use std::time::{Duration, Instant};
    use tao::platform::windows::WindowExtWindows;

    type Hwnd = *mut c_void;

    #[link(name = "user32")]
    unsafe extern "system" {
        fn EnumWindows(callback: extern "system" fn(Hwnd, isize) -> i32, lparam: isize) -> i32;
        fn GetWindowTextW(hwnd: Hwnd, buffer: *mut u16, max_count: i32) -> i32;
        fn GetClassNameW(hwnd: Hwnd, buffer: *mut u16, max_count: i32) -> i32;
        fn IsWindow(hwnd: Hwnd) -> i32;
        fn IsWindowVisible(hwnd: Hwnd) -> i32;
        fn SetParent(child: Hwnd, parent: Hwnd) -> Hwnd;
        fn GetParent(hwnd: Hwnd) -> Hwnd;
        fn GetWindowLongPtrW(hwnd: Hwnd, index: i32) -> isize;
        fn SetWindowLongPtrW(hwnd: Hwnd, index: i32, value: isize) -> isize;
        fn SetWindowPos(
            hwnd: Hwnd,
            insert_after: Hwnd,
            x: i32,
            y: i32,
            cx: i32,
            cy: i32,
            flags: u32,
        ) -> i32;
        fn ShowWindow(hwnd: Hwnd, command: i32) -> i32;
        fn PostMessageW(hwnd: Hwnd, message: u32, wparam: usize, lparam: isize) -> i32;
        fn GetWindowThreadProcessId(hwnd: Hwnd, process_id: *mut u32) -> u32;
        fn EnumChildWindows(
            parent: Hwnd,
            callback: extern "system" fn(Hwnd, isize) -> i32,
            lparam: isize,
        ) -> i32;
        fn GetWindowRect(hwnd: Hwnd, rect: *mut RectWin) -> i32;
        fn SetWindowRgn(hwnd: Hwnd, region: Hwnd, redraw: i32) -> i32;
    }

    #[link(name = "gdi32")]
    unsafe extern "system" {
        fn CreateRectRgn(left: i32, top: i32, right: i32, bottom: i32) -> Hwnd;
    }

    #[repr(C)]
    #[derive(Clone, Copy, Default)]
    struct RectWin {
        left: i32,
        top: i32,
        right: i32,
        bottom: i32,
    }

    #[link(name = "kernel32")]
    unsafe extern "system" {
        fn OpenProcess(access: u32, inherit: i32, process_id: u32) -> Hwnd;
        fn QueryFullProcessImageNameW(
            process: Hwnd,
            flags: u32,
            buffer: *mut u16,
            size: *mut u32,
        ) -> i32;
        fn CloseHandle(handle: Hwnd) -> i32;
    }

    const GWL_STYLE: i32 = -16;
    const GWL_EXSTYLE: i32 = -20;
    const WS_POPUP: isize = 0x8000_0000u32 as i32 as isize;
    const WS_CHILD: isize = 0x4000_0000;
    const WS_VISIBLE: isize = 0x1000_0000;
    const WS_CLIPSIBLINGS: isize = 0x0400_0000;
    const WS_CAPTION: isize = 0x00C0_0000;
    const WS_THICKFRAME: isize = 0x0004_0000;
    const WS_MINIMIZEBOX: isize = 0x0002_0000;
    const WS_MAXIMIZEBOX: isize = 0x0001_0000;
    const WS_SYSMENU: isize = 0x0008_0000;
    const WS_BORDER: isize = 0x0080_0000;
    const WS_DLGFRAME: isize = 0x0040_0000;
    const WS_EX_DLGMODALFRAME: isize = 0x0000_0001;
    const WS_EX_WINDOWEDGE: isize = 0x0000_0100;
    const WS_EX_CLIENTEDGE: isize = 0x0000_0200;
    const FRAME_STRIP: isize = WS_POPUP
        | WS_CAPTION
        | WS_THICKFRAME
        | WS_MINIMIZEBOX
        | WS_MAXIMIZEBOX
        | WS_SYSMENU
        | WS_BORDER
        | WS_DLGFRAME;
    const SWP_FRAMECHANGED: u32 = 0x0020;
    const SWP_NOACTIVATE: u32 = 0x0010;
    const SW_HIDE: i32 = 0;
    const SW_SHOW: i32 = 5;
    const WM_CLOSE: u32 = 0x0010;
    const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;
    const SEARCH_DEADLINE: Duration = Duration::from_secs(20);
    const SEARCH_INTERVAL: Duration = Duration::from_millis(25);
    const TITLE_INTERVAL: Duration = Duration::from_secs(2);

    struct Shared {
        state: Mutex<SurfaceState>,
        insets: Mutex<InsetsCache>,
    }

    pub(crate) struct EmbeddedBrave {
        shared: Arc<Shared>,
    }

    extern "system" fn collect_window(hwnd: Hwnd, lparam: isize) -> i32 {
        let windows = unsafe { &mut *(lparam as *mut Vec<isize>) };
        windows.push(hwnd as isize);
        1
    }

    fn top_level_windows() -> Vec<isize> {
        let mut windows: Vec<isize> = Vec::new();
        unsafe {
            EnumWindows(collect_window, &mut windows as *mut Vec<isize> as isize);
        }
        windows
    }

    fn window_text(hwnd: isize) -> String {
        let mut buffer = vec![0u16; 512];
        let length = unsafe { GetWindowTextW(hwnd as Hwnd, buffer.as_mut_ptr(), 512) };
        if length <= 0 {
            return String::new();
        }
        String::from_utf16_lossy(&buffer[..length as usize])
    }

    fn window_class(hwnd: isize) -> String {
        let mut buffer = vec![0u16; 256];
        let length = unsafe { GetClassNameW(hwnd as Hwnd, buffer.as_mut_ptr(), 256) };
        if length <= 0 {
            return String::new();
        }
        String::from_utf16_lossy(&buffer[..length as usize])
    }

    fn process_is_brave(hwnd: isize) -> bool {
        let mut pid: u32 = 0;
        unsafe {
            GetWindowThreadProcessId(hwnd as Hwnd, &mut pid);
        }
        if pid == 0 {
            return false;
        }
        let process = unsafe { OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, 0, pid) };
        if process.is_null() {
            return false;
        }
        let mut buffer = vec![0u16; 1024];
        let mut size = buffer.len() as u32;
        let ok = unsafe {
            QueryFullProcessImageNameW(process, 0, buffer.as_mut_ptr(), &mut size)
        };
        unsafe {
            CloseHandle(process);
        }
        if ok == 0 {
            return false;
        }
        let path = String::from_utf16_lossy(&buffer[..size as usize]).to_lowercase();
        path.ends_with("\\brave.exe")
    }

    fn brave_exe() -> Option<PathBuf> {
        let mut candidates = Vec::new();
        if let Ok(path) = std::env::var("ELITE_BRAVE_EXE") {
            candidates.push(PathBuf::from(path));
        }
        for var in ["ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA"] {
            if let Ok(base) = std::env::var(var) {
                candidates.push(
                    PathBuf::from(base)
                        .join("BraveSoftware")
                        .join("Brave-Browser")
                        .join("Application")
                        .join("brave.exe"),
                );
            }
        }
        candidates.into_iter().find(|path| path.is_file())
    }

    fn logical_bounds(main_window: &Window, bounds: Rect) -> (f64, f64, f64, f64) {
        let scale = main_window.scale_factor();
        let position = bounds.position.to_logical::<f64>(scale);
        let size = bounds.size.to_logical::<f64>(scale);
        (position.x, position.y, size.width, size.height)
    }

    fn watch_title(shared: Arc<Shared>, proxy: tao::event_loop::EventLoopProxy<BrowserEvent>) {
        std::thread::spawn(move || {
            let mut last = String::new();
            loop {
                let (hwnd, desired_visible, closed) = {
                    let state = shared.state.lock().unwrap_or_else(|e| e.into_inner());
                    (state.hwnd, state.desired_visible, state.closed)
                };
                if closed {
                    break;
                }
                let Some(hwnd) = hwnd else {
                    break;
                };
                if unsafe { IsWindow(hwnd as Hwnd) } == 0 {
                    break;
                }
                if desired_visible {
                    let session = classify_title(&window_text(hwnd)).to_string();
                    if session != last {
                        last = session.clone();
                        let _ = proxy.send_event(BrowserEvent::LinkedInSession(session));
                    }
                }
                std::thread::sleep(TITLE_INTERVAL);
            }
        });
    }

    fn search_window(
        before: HashSet<isize>,
        shared: Arc<Shared>,
        proxy: tao::event_loop::EventLoopProxy<BrowserEvent>,
    ) {
        let deadline = Instant::now() + SEARCH_DEADLINE;
        let mut found = None;
        while Instant::now() < deadline {
            for hwnd in top_level_windows() {
                if before.contains(&hwnd) {
                    continue;
                }
                if unsafe { IsWindowVisible(hwnd as Hwnd) } == 0 {
                    continue;
                }
                if window_class(hwnd) != "Chrome_WidgetWin_1" {
                    continue;
                }
                if !process_is_brave(hwnd) {
                    continue;
                }
                found = Some(hwnd);
                break;
            }
            if found.is_some() {
                break;
            }
            std::thread::sleep(SEARCH_INTERVAL);
        }
        let Some(hwnd) = found else {
            shared
                .state
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .mark_failed();
            eprintln!("embedded brave window not found");
            return;
        };
        unsafe {
            ShowWindow(hwnd as Hwnd, SW_HIDE);
        }
        let (announce, bounds, closed) = {
            let mut state = shared.state.lock().unwrap_or_else(|e| e.into_inner());
            let announce = state.found(hwnd);
            (announce, state.bounds, state.closed)
        };
        if closed {
            unsafe {
                PostMessageW(hwnd as Hwnd, WM_CLOSE, 0, 0);
            }
            return;
        }
        watch_title(Arc::clone(&shared), proxy.clone());
        if announce {
            let (x, y, width, height) = bounds;
            let _ = proxy.send_event(BrowserEvent::LinkedIn {
                visible: true,
                x,
                y,
                width,
                height,
            });
        }
    }

    impl EmbeddedBrave {
        pub(crate) fn show(
            main_window: &Window,
            bounds: Rect,
            profile_dir: &str,
            proxy: tao::event_loop::EventLoopProxy<BrowserEvent>,
        ) -> Result<Self, String> {
            let before: HashSet<isize> = top_level_windows().into_iter().collect();
            let exe = brave_exe().ok_or_else(|| "brave executable not found".to_string())?;
            std::process::Command::new(exe)
                .arg(format!("--profile-directory={profile_dir}"))
                .arg("--window-position=-32000,-32000")
                .arg("--window-size=800,600")
                .arg("--app=https://www.linkedin.com/feed/")
                .spawn()
                .map_err(|error| error.to_string())?;
            let shared = Arc::new(Shared {
                state: Mutex::new(SurfaceState::pending(logical_bounds(main_window, bounds))),
                insets: Mutex::new(InsetsCache::default()),
            });
            let search_shared = Arc::clone(&shared);
            std::thread::Builder::new()
                .name("embedded-brave-search".to_string())
                .spawn(move || search_window(before, search_shared, proxy))
                .map_err(|error| error.to_string())?;
            Ok(Self { shared })
        }

        fn strip_frame_style(&self, hwnd: isize) {
            let child = hwnd as Hwnd;
            unsafe {
                let style = GetWindowLongPtrW(child, GWL_STYLE);
                let visible_bit = if IsWindowVisible(child) != 0 {
                    WS_VISIBLE
                } else {
                    0
                };
                let stripped = (style & !FRAME_STRIP & !WS_VISIBLE)
                    | WS_CHILD
                    | visible_bit
                    | WS_CLIPSIBLINGS;
                if stripped != style {
                    SetWindowLongPtrW(child, GWL_STYLE, stripped);
                }
                let ex_style = GetWindowLongPtrW(child, GWL_EXSTYLE);
                let stripped_ex =
                    ex_style & !WS_EX_DLGMODALFRAME & !WS_EX_WINDOWEDGE & !WS_EX_CLIENTEDGE;
                if stripped_ex != ex_style {
                    SetWindowLongPtrW(child, GWL_EXSTYLE, stripped_ex);
                }
            }
        }

        fn embed(&self, main_window: &Window, hwnd: isize) {
            unsafe {
                ShowWindow(hwnd as Hwnd, SW_HIDE);
            }
            self.strip_frame_style(hwnd);
            unsafe {
                SetParent(hwnd as Hwnd, main_window.hwnd() as Hwnd);
            }
            self.shared
                .insets
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .invalidate();
        }

        fn measured_insets(&self, hwnd: isize) -> Option<(i32, i32, i32, i32)> {
            let mut outer = RectWin::default();
            if unsafe { GetWindowRect(hwnd as Hwnd, &mut outer) } == 0 {
                return None;
            }
            let mut children: Vec<isize> = Vec::new();
            unsafe {
                EnumChildWindows(
                    hwnd as Hwnd,
                    collect_window,
                    &mut children as *mut Vec<isize> as isize,
                );
            }
            for child in children {
                if window_class(child) != "Chrome_RenderWidgetHostHWND" {
                    continue;
                }
                let mut inner = RectWin::default();
                if unsafe { GetWindowRect(child as Hwnd, &mut inner) } == 0 {
                    continue;
                }
                let left = inner.left - outer.left;
                let top = inner.top - outer.top;
                let right = outer.right - inner.right;
                let bottom = outer.bottom - inner.bottom;
                if (0..=16).contains(&left)
                    && (0..=64).contains(&top)
                    && (0..=16).contains(&right)
                    && (0..=16).contains(&bottom)
                {
                    return Some((left, top, right, bottom));
                }
            }
            None
        }

        fn content_insets(&self, hwnd: isize, scale: f64) -> (i32, i32, i32, i32) {
            if let Some(insets) = self
                .shared
                .insets
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .get(scale)
            {
                return insets;
            }
            match self.measured_insets(hwnd) {
                Some(insets) => {
                    self.shared
                        .insets
                        .lock()
                        .unwrap_or_else(|e| e.into_inner())
                        .store(scale, insets);
                    insets
                }
                None => (7, 30, 7, 7),
            }
        }

        pub(crate) fn position(&self, main_window: &Window, bounds: Rect) {
            let logical = logical_bounds(main_window, bounds);
            let hwnd = {
                let mut state = self.shared.state.lock().unwrap_or_else(|e| e.into_inner());
                state.request_position(logical)
            };
            let Some(hwnd) = hwnd else {
                return;
            };
            if unsafe { IsWindow(hwnd as Hwnd) } == 0 {
                self.shared
                    .state
                    .lock()
                    .unwrap_or_else(|e| e.into_inner())
                    .mark_failed();
                return;
            }
            let was_visible = unsafe { IsWindowVisible(hwnd as Hwnd) } != 0;
            let reparented =
                unsafe { GetParent(hwnd as Hwnd) } != main_window.hwnd() as Hwnd;
            if reparented {
                self.embed(main_window, hwnd);
            }
            self.strip_frame_style(hwnd);
            let scale = main_window.scale_factor();
            let (x_logical, y_logical, width_logical, height_logical) = logical;
            let x = (x_logical * scale).round() as i32;
            let y = (y_logical * scale).round() as i32;
            let width = (width_logical * scale).round().max(1.0) as i32;
            let height = (height_logical * scale).round().max(1.0) as i32;
            let (inset_left, inset_top, inset_right, inset_bottom) =
                self.content_insets(hwnd, scale);
            unsafe {
                SetWindowPos(
                    hwnd as Hwnd,
                    std::ptr::null_mut(),
                    x - inset_left,
                    y - inset_top,
                    width + inset_left + inset_right,
                    height + inset_top + inset_bottom,
                    SWP_FRAMECHANGED | SWP_NOACTIVATE,
                );
                let region = CreateRectRgn(
                    inset_left,
                    inset_top,
                    inset_left + width,
                    inset_top + height,
                );
                if !region.is_null() {
                    SetWindowRgn(hwnd as Hwnd, region, 1);
                }
                if reparented || !was_visible {
                    ShowWindow(hwnd as Hwnd, SW_SHOW);
                }
            }
        }

        pub(crate) fn hide(&self) {
            let hwnd = {
                let mut state = self.shared.state.lock().unwrap_or_else(|e| e.into_inner());
                state.desired_visible = false;
                state.hwnd
            };
            if let Some(hwnd) = hwnd {
                if unsafe { IsWindow(hwnd as Hwnd) } != 0 {
                    unsafe {
                        ShowWindow(hwnd as Hwnd, SW_HIDE);
                    }
                }
            }
        }

        pub(crate) fn close(&self) {
            let hwnd = {
                let mut state = self.shared.state.lock().unwrap_or_else(|e| e.into_inner());
                state.closed = true;
                state.desired_visible = false;
                state.hwnd
            };
            if let Some(hwnd) = hwnd {
                if unsafe { IsWindow(hwnd as Hwnd) } != 0 {
                    unsafe {
                        PostMessageW(hwnd as Hwnd, WM_CLOSE, 0, 0);
                    }
                }
            }
        }

        pub(crate) fn is_alive(&self) -> bool {
            let state = *self.shared.state.lock().unwrap_or_else(|e| e.into_inner());
            let window_alive = state
                .hwnd
                .map(|hwnd| unsafe { IsWindow(hwnd as Hwnd) } != 0)
                .unwrap_or(false);
            state.is_alive(window_alive)
        }

        pub(crate) fn title(&self) -> String {
            let hwnd = self
                .shared
                .state
                .lock()
                .unwrap_or_else(|e| e.into_inner())
                .hwnd;
            hwnd.map(window_text).unwrap_or_default()
        }
    }

}

#[cfg(windows)]
pub(crate) use windows_impl::EmbeddedBrave;

#[cfg(not(windows))]
pub(crate) struct EmbeddedBrave;

#[cfg(not(windows))]
impl EmbeddedBrave {
    pub(crate) fn show(
        _main_window: &Window,
        _bounds: Rect,
        _profile_dir: &str,
        _proxy: tao::event_loop::EventLoopProxy<BrowserEvent>,
    ) -> Result<Self, String> {
        Err("embedded brave is windows only".to_string())
    }

    pub(crate) fn position(&self, _main_window: &Window, _bounds: Rect) {}
    pub(crate) fn hide(&self) {}
    pub(crate) fn close(&self) {}
    pub(crate) fn is_alive(&self) -> bool {
        false
    }
    pub(crate) fn title(&self) -> String {
        String::new()
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn pending_surface_announces_only_when_still_desired() {
        let mut state = SurfaceState::pending((0.0, 0.0, 100.0, 100.0));
        assert!(state.is_alive(false));
        assert_eq!(state.request_position((1.0, 2.0, 100.0, 100.0)), None);
        assert!(state.found(42));
        assert_eq!(state.request_position((3.0, 4.0, 100.0, 100.0)), Some(42));
        assert!(state.is_alive(true));
        assert!(!state.is_alive(false));
        let mut hidden = SurfaceState::pending((0.0, 0.0, 100.0, 100.0));
        hidden.desired_visible = false;
        assert!(!hidden.found(7));
        let mut failed = SurfaceState::pending((0.0, 0.0, 100.0, 100.0));
        failed.mark_failed();
        assert!(!failed.is_alive(true));
    }

    #[test]
    fn insets_cache_is_scoped_by_scale_and_invalidated_on_reparent() {
        let mut cache = InsetsCache::default();
        assert_eq!(cache.get(1.0), None);
        cache.store(1.0, (7, 30, 7, 7));
        assert_eq!(cache.get(1.0), Some((7, 30, 7, 7)));
        assert_eq!(cache.get(1.5), None);
        cache.invalidate();
        assert_eq!(cache.get(1.0), None);
    }

    #[test]
    fn title_classification_uses_visible_markers_only() {
        assert_eq!(classify_title("(19) Feed | LinkedIn"), "active");
        assert_eq!(classify_title("LinkedIn Login, Sign in | LinkedIn"), "expired");
        assert_eq!(classify_title("www.linkedin.com_/feed/"), "unknown");
        assert_eq!(classify_title("Brave"), "unknown");
    }
}
