use wry::WebView;
#[cfg(windows)]
use wry::WebViewExtWindows;

// Overlay region: the main webview is clipped to the rects the local page
// reports (header/menus) and raised above the child webviews (internal
// and telegram slots), so the child page shows and receives input
// everywhere else. An empty list clears the clip and raises the child
// webviews again, in order. Child bounds are never changed here.
// Non-Windows builds keep this a no-op.
#[cfg(windows)]
#[repr(C)]
struct Rect {
    left: i32,
    top: i32,
    right: i32,
    bottom: i32,
}

#[cfg(windows)]
#[link(name = "user32")]
unsafe extern "system" {
    fn GetWindowRgnBox(hwnd: *mut std::ffi::c_void, rect: *mut Rect) -> i32;
    fn SetWindowRgn(
        hwnd: *mut std::ffi::c_void,
        region: *mut std::ffi::c_void,
        redraw: i32,
    ) -> i32;
    fn SetWindowPos(
        hwnd: *mut std::ffi::c_void,
        insert_after: *mut std::ffi::c_void,
        x: i32,
        y: i32,
        cx: i32,
        cy: i32,
        flags: u32,
    ) -> i32;
}

#[cfg(windows)]
#[link(name = "gdi32")]
unsafe extern "system" {
    fn CreateRectRgn(left: i32, top: i32, right: i32, bottom: i32) -> *mut std::ffi::c_void;
    fn CombineRgn(
        dest: *mut std::ffi::c_void,
        src1: *mut std::ffi::c_void,
        src2: *mut std::ffi::c_void,
        mode: i32,
    ) -> i32;
    fn DeleteObject(object: *mut std::ffi::c_void) -> i32;
}

// Last successfully applied region on this thread: main window,
// child windows and the normalized device-pixel rects. Re-applying
// the identical region only recreates GDI regions, re-clips and
// repaints, so identical calls are skipped entirely.
#[cfg(windows)]
thread_local! {
    static LAST_OVERLAY_REGION: std::cell::RefCell<
        Option<(isize, Vec<isize>, Vec<(i32, i32, i32, i32)>)>,
    > = const { std::cell::RefCell::new(None) };
}

// Whether the window still carries a region with the expected
// bounding box. Guards the cache against HWND reuse or an external
// clear between identical calls; a mismatch just re-applies.
#[cfg(windows)]
fn region_still_applied(main_hwnd: *mut std::ffi::c_void, rects: &[(i32, i32, i32, i32)]) -> bool {
    const NULLREGION: i32 = 1;
    const ERROR: i32 = 0;
    let mut bounds = Rect {
        left: 0,
        top: 0,
        right: 0,
        bottom: 0,
    };
    let kind = unsafe { GetWindowRgnBox(main_hwnd, &mut bounds) };
    if kind == NULLREGION || kind == ERROR {
        return false;
    }
    let left = rects.iter().map(|rect| rect.0).min().unwrap_or(0);
    let top = rects.iter().map(|rect| rect.1).min().unwrap_or(0);
    let right = rects.iter().map(|rect| rect.2).max().unwrap_or(0);
    let bottom = rects.iter().map(|rect| rect.3).max().unwrap_or(0);
    bounds.left == left && bounds.top == top && bounds.right == right && bounds.bottom == bottom
}

#[cfg(windows)]
pub(crate) fn apply_overlay_region(
    main_webview: Option<&WebView>,
    child_webviews: &[&WebView],
    scale_factor: f64,
    rects: &[(f64, f64, f64, f64)],
) {
    const RGN_OR: i32 = 2;
    const SWP_NOSIZE: u32 = 0x0001;
    const SWP_NOMOVE: u32 = 0x0002;
    const SWP_NOACTIVATE: u32 = 0x0010;
    // HWND_TOP is the null handle: raise without moving, resizing or
    // activating the window.
    let raise = |hwnd: *mut std::ffi::c_void| unsafe {
        SetWindowPos(
            hwnd,
            std::ptr::null_mut(),
            0,
            0,
            0,
            0,
            SWP_NOMOVE | SWP_NOSIZE | SWP_NOACTIVATE,
        );
    };
    let Some(main_webview) = main_webview else {
        return;
    };
    let main_hwnd = main_webview.hwnd().0;
    if main_hwnd.is_null() {
        return;
    }
    let scale = if scale_factor.is_finite() && scale_factor > 0.0 {
        scale_factor
    } else {
        1.0
    };
    // Normalize to device pixels first: identical integer rects are
    // the same region, whatever float jitter produced them.
    let mut normalized: Vec<(i32, i32, i32, i32)> = Vec::with_capacity(rects.len());
    for &(x, y, width, height) in rects {
        if !x.is_finite() || !y.is_finite() || !width.is_finite() || !height.is_finite() {
            continue;
        }
        let left = (x * scale).round() as i32;
        let top = (y * scale).round() as i32;
        let right = ((x + width) * scale).round() as i32;
        let bottom = ((y + height) * scale).round() as i32;
        if right <= left || bottom <= top {
            continue;
        }
        normalized.push((left, top, right, bottom));
    }
    let child_hwnds: Vec<isize> = child_webviews
        .iter()
        .map(|child_webview| child_webview.hwnd().0 as isize)
        .collect();
    let cache_hit = LAST_OVERLAY_REGION.with(|cache| {
        cache
            .borrow()
            .as_ref()
            .is_some_and(|(main, children, cached)| {
                *main == main_hwnd as isize && *children == child_hwnds && *cached == normalized
            })
    });
    if cache_hit {
        // An empty region is already clear on a fresh window and this
        // function is the only SetWindowRgn site, so the cached empty
        // state needs no re-check. A clipped region is verified by
        // its bounding box before skipping.
        if normalized.is_empty() || region_still_applied(main_hwnd, &normalized) {
            return;
        }
    }
    let remember = || {
        LAST_OVERLAY_REGION.with(|cache| {
            *cache.borrow_mut() =
                Some((main_hwnd as isize, child_hwnds.clone(), normalized.clone()));
        });
    };
    let mut combined: *mut std::ffi::c_void = std::ptr::null_mut();
    let mut complete = true;
    for &(left, top, right, bottom) in &normalized {
        let region = unsafe { CreateRectRgn(left, top, right, bottom) };
        if region.is_null() {
            complete = false;
            continue;
        }
        if combined.is_null() {
            combined = region;
        } else {
            let combined_kind = unsafe { CombineRgn(combined, combined, region, RGN_OR) };
            if combined_kind == 0 {
                complete = false;
            }
            unsafe {
                DeleteObject(region);
            }
        }
    }
    if combined.is_null() {
        // Empty list: clear the clip and raise the child webviews.
        let cleared = unsafe { SetWindowRgn(main_hwnd, std::ptr::null_mut(), 1) };
        for child_webview in child_webviews {
            let child_hwnd = child_webview.hwnd().0;
            if !child_hwnd.is_null() {
                raise(child_hwnd);
            }
        }
        if normalized.is_empty() && cleared != 0 {
            remember();
        }
        return;
    }
    let applied = unsafe { SetWindowRgn(main_hwnd, combined, 1) };
    if applied == 0 {
        // The system did not take ownership of the region.
        unsafe {
            DeleteObject(combined);
        }
        return;
    }
    raise(main_hwnd);
    if complete {
        remember();
    }
}

#[cfg(not(windows))]
pub(crate) fn apply_overlay_region(
    _main_webview: Option<&WebView>,
    _child_webviews: &[&WebView],
    _scale_factor: f64,
    _rects: &[(f64, f64, f64, f64)],
) {
}

// Forget the cached region so the next apply re-clips and re-raises
// even when the rects are unchanged. Child create/show/hide changes
// z-order underneath the cache: without this, an identical overlay
// call is skipped as a cache hit and the main webview can stay under
// a newly shown child (or the children under a clipped main).
#[cfg(windows)]
pub(crate) fn invalidate_overlay_region() {
    LAST_OVERLAY_REGION.with(|cache| *cache.borrow_mut() = None);
}

#[cfg(not(windows))]
pub(crate) fn invalidate_overlay_region() {}
