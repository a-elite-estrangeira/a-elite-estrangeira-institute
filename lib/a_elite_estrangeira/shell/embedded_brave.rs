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

#[cfg(windows)]
mod windows_impl {
    use super::*;
    use std::collections::HashSet;
    use std::ffi::c_void;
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
    const WS_POPUP: isize = 0x8000_0000u32 as i32 as isize;
    const WS_CHILD: isize = 0x4000_0000;
    const WS_VISIBLE: isize = 0x1000_0000;
    const WS_CLIPSIBLINGS: isize = 0x0400_0000;
    const WS_CAPTION: isize = 0x00C0_0000;
    const WS_THICKFRAME: isize = 0x0004_0000;
    const WS_MINIMIZEBOX: isize = 0x0002_0000;
    const WS_MAXIMIZEBOX: isize = 0x0001_0000;
    const WS_SYSMENU: isize = 0x0008_0000;
    const SWP_FRAMECHANGED: u32 = 0x0020;
    const SWP_SHOWWINDOW: u32 = 0x0040;
    const SW_HIDE: i32 = 0;
    const SW_SHOW: i32 = 5;
    const WM_CLOSE: u32 = 0x0010;
    const PROCESS_QUERY_LIMITED_INFORMATION: u32 = 0x1000;

    pub(crate) struct EmbeddedBrave {
        hwnd: isize,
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
                .arg("--app=https://www.linkedin.com/feed/")
                .spawn()
                .map_err(|error| error.to_string())?;

            let deadline = Instant::now() + Duration::from_secs(20);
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
                std::thread::sleep(Duration::from_millis(250));
            }

            let hwnd = found.ok_or_else(|| "embedded brave window not found".to_string())?;
            let embedded = Self { hwnd };
            embedded.embed(main_window);
            embedded.position(main_window, bounds);
            embedded.watch_title(proxy);
            Ok(embedded)
        }

        fn embed(&self, main_window: &Window) {
            let child = self.hwnd as Hwnd;
            let parent = main_window.hwnd() as Hwnd;
            unsafe {
                let style = GetWindowLongPtrW(child, GWL_STYLE);
                let style = (style
                    & !WS_POPUP
                    & !WS_CAPTION
                    & !WS_THICKFRAME
                    & !WS_MINIMIZEBOX
                    & !WS_MAXIMIZEBOX
                    & !WS_SYSMENU)
                    | WS_CHILD
                    | WS_VISIBLE
                    | WS_CLIPSIBLINGS;
                SetWindowLongPtrW(child, GWL_STYLE, style);
                SetParent(child, parent);
            }
        }

        pub(crate) fn position(&self, main_window: &Window, bounds: Rect) {
            if unsafe { IsWindow(self.hwnd as Hwnd) } == 0 {
                return;
            }
            if unsafe { GetParent(self.hwnd as Hwnd) } != main_window.hwnd() as Hwnd {
                self.embed(main_window);
            }
            let scale = main_window.scale_factor();
            let position = bounds.position.to_logical::<f64>(scale);
            let size = bounds.size.to_logical::<f64>(scale);
            let x = (position.x * scale).round() as i32;
            let y = (position.y * scale).round() as i32;
            let width = (size.width * scale).round().max(1.0) as i32;
            let height = (size.height * scale).round().max(1.0) as i32;
            unsafe {
                ShowWindow(self.hwnd as Hwnd, SW_SHOW);
                SetWindowPos(
                    self.hwnd as Hwnd,
                    std::ptr::null_mut(),
                    x,
                    y,
                    width,
                    height,
                    SWP_FRAMECHANGED | SWP_SHOWWINDOW,
                );
            }
        }

        pub(crate) fn hide(&self) {
            if unsafe { IsWindow(self.hwnd as Hwnd) } != 0 {
                unsafe {
                    ShowWindow(self.hwnd as Hwnd, SW_HIDE);
                }
            }
        }

        pub(crate) fn close(&self) {
            if unsafe { IsWindow(self.hwnd as Hwnd) } != 0 {
                unsafe {
                    PostMessageW(self.hwnd as Hwnd, WM_CLOSE, 0, 0);
                }
            }
        }

        pub(crate) fn is_alive(&self) -> bool {
            unsafe { IsWindow(self.hwnd as Hwnd) != 0 }
        }

        pub(crate) fn title(&self) -> String {
            window_text(self.hwnd)
        }

        fn watch_title(&self, proxy: tao::event_loop::EventLoopProxy<BrowserEvent>) {
            let hwnd = self.hwnd;
            std::thread::spawn(move || {
                let mut last = String::new();
                for _ in 0..90 {
                    if unsafe { IsWindow(hwnd as Hwnd) } == 0 {
                        break;
                    }
                    let state = classify_title(&window_text(hwnd)).to_string();
                    if state != last {
                        last = state.clone();
                        let _ = proxy.send_event(BrowserEvent::LinkedInSession(state));
                    }
                    std::thread::sleep(Duration::from_secs(2));
                }
            });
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
    fn title_classification_uses_visible_markers_only() {
        assert_eq!(classify_title("(19) Feed | LinkedIn"), "active");
        assert_eq!(classify_title("LinkedIn Login, Sign in | LinkedIn"), "expired");
        assert_eq!(classify_title("www.linkedin.com_/feed/"), "unknown");
        assert_eq!(classify_title("Brave"), "unknown");
    }
}
