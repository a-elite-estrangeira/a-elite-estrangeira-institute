from __future__ import annotations

import json
import time

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from career_browser import (
    RESUME_EMBEDDED_SCOPE,
    RESUME_EXTERNAL_SCOPE,
    RESUME_JOBS_URL,
    RESUME_MAX_ATTEMPTS,
    RESUME_MAX_BYTES,
    RESUME_STOP_MARKERS,
    _brave_exe,
    _brave_profile_dir,
    _launch_external_brave,
    _resume_pdf_names,
    _resume_stop_marker,
    _validate_resume_files,
)
from desktop_uia import desktop
from operator_common import _cap_str


def _resume_selectors(scope):
    return {
        "jobs": (
            scope + "//link[name='Jobs']",
            scope + "//link[name*='Jobs']",
            scope + "//listitem[name='Jobs']//link",
        ),
        "preferences": (
            scope + "//link[name='Preferences']",
            scope + "//button[name='Preferences']",
            scope + "//listitem[name='Preferences']//link",
            scope + "//*[name='Preferences']",
        ),
        "data": (
            scope + "//*[name*='Resumes and application data']",
            scope + "//link[name='Resumes and application data']",
            scope + "//button[name='Resumes and application data']",
        ),
        "upload": (
            scope + "//button[name='Upload resume']",
            scope + "//button[name='Upload']",
            scope + "//link[name='Upload resume']",
            scope + "//*[name='Upload resume']",
        ),
        "done": (
            scope + "//button[name='Done']",
            scope + "//button[name='Save']",
        ),
        "heading": scope + "//text[name='Resumes and application data']",
        "pdfs": scope + "//*[name*='.pdf']",
    }


RESUME_DIALOG_EDIT_SELECTORS = (
    "//form[name*='LinkedIn - Brave']//form[class='#32770']"
    "//container[class='Edit']",
    "//form[name='A Elite Estrangeira']//form[class='#32770']"
    "//container[class='Edit']",
    "//form[class='#32770']//container[class='Edit']",
    "//form[name='Open']//text[name*='File name']",
    "//form[name='Open']//combobox[name*='File name']",
    "//form[name='Abrir']//text[name*='Nome do arquivo']",
    "//form[name='Abrir']//combobox[name*='Nome do arquivo']",
    "//text[name*='File name']",
    "//combobox[name*='File name']",
)
RESUME_DIALOG_OPEN_SELECTORS = (
    "//form[name*='LinkedIn - Brave']//form[class='#32770']"
    "//container[name='Open'][class='Button']",
    "//form[name*='LinkedIn - Brave']//form[class='#32770']"
    "//container[name='Abrir'][class='Button']",
    "//form[class='#32770']//container[name='Open'][class='Button']",
    "//form[class='#32770']//container[name='Abrir'][class='Button']",
    "//form[name='Open']//button[name='Open']",
    "//form[name='Abrir']//button[name='Abrir']",
    "//button[name='Open']",
    "//button[name='Abrir']",
)
RESUME_DIALOG_PRESENT_SELECTORS = (
    "//form[name*='LinkedIn - Brave']//form[class='#32770']"
    "//container[name='File name:']",
    "//form[name='A Elite Estrangeira']//form[class='#32770']"
    "//container[name='File name:']",
)


DRAG_PS = r"""
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
if (-not ('NativeMouse' -as [type])) {
  Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class NativeMouse {
  [DllImport("user32.dll")] public static extern bool SetCursorPos(int x, int y);
  [DllImport("user32.dll")] public static extern void mouse_event(uint flags, uint dx, uint dy, uint data, IntPtr extra);
  [DllImport("user32.dll")] public static extern bool SetForegroundWindow(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern IntPtr GetForegroundWindow();
  [DllImport("user32.dll")] public static extern uint GetWindowThreadProcessId(IntPtr hwnd, IntPtr pid);
  [DllImport("kernel32.dll")] public static extern uint GetCurrentThreadId();
  [DllImport("user32.dll")] public static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool attach);
  [DllImport("user32.dll")] public static extern bool BringWindowToTop(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern bool ShowWindow(IntPtr hwnd, int command);
  [DllImport("user32.dll")] public static extern bool IsIconic(IntPtr hwnd);
  [DllImport("user32.dll")] public static extern bool IsZoomed(IntPtr hwnd);
  public static bool ForceForeground(IntPtr hwnd) {
    IntPtr fg = GetForegroundWindow();
    uint fgThread = GetWindowThreadProcessId(fg, IntPtr.Zero);
    uint curThread = GetCurrentThreadId();
    bool attached = false;
    if (fgThread != curThread) attached = AttachThreadInput(curThread, fgThread, true);
    if (IsIconic(hwnd)) ShowWindow(hwnd, 9);
    else if (IsZoomed(hwnd)) ShowWindow(hwnd, 3);
    else ShowWindow(hwnd, 5);
    BringWindowToTop(hwnd);
    bool ok = SetForegroundWindow(hwnd);
    if (attached) AttachThreadInput(curThread, fgThread, false);
    return ok;
  }
}
'@
}
$request = ConvertFrom-Json $env:DRAG_ARG
$file = [string]$request.file
$targetX = [int]$request.x
$targetY = [int]$request.y
$folder = Split-Path $file
$name = Split-Path $file -Leaf
$base = [IO.Path]::GetFileNameWithoutExtension($name)
$root = [System.Windows.Automation.AutomationElement]::RootElement
function ExplorerWindows {
  $found = @()
  $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($w in $wins) {
    try { if ($w.Current.ClassName -eq 'CabinetWClass') { $found += $w } } catch { }
  }
  return $found
}
$before = @{}
foreach ($w in (ExplorerWindows)) {
  try { $before[[int]$w.Current.NativeWindowHandle] = $true } catch { }
}
Start-Process explorer.exe -ArgumentList $folder
$win = $null
$deadline = [DateTime]::UtcNow.AddSeconds(10)
while (-not $win -and [DateTime]::UtcNow -lt $deadline) {
  foreach ($w in (ExplorerWindows)) {
    try {
      if (-not $before.ContainsKey([int]$w.Current.NativeWindowHandle)) { $win = $w; break }
    } catch { }
  }
  if (-not $win) { Start-Sleep -Milliseconds 300 }
}
if (-not $win) {
  @{ ok = $false; error = 'explorer window did not appear' } | ConvertTo-Json -Compress
  return
}
$owned = $true
Start-Sleep -Milliseconds 800
try {
  $pattern = $null
  if ($win.TryGetCurrentPattern([System.Windows.Automation.TransformPattern]::Pattern, [ref]$pattern)) {
    if ($pattern.Current.CanMove) { $pattern.Move(0, 0) }
    if ($pattern.Current.CanResize) { $pattern.Resize(520, 420) }
  }
} catch { }
Start-Sleep -Milliseconds 500
$item = $null
$deadline = [DateTime]::UtcNow.AddSeconds(10)
while (-not $item -and [DateTime]::UtcNow -lt $deadline) {
  try {
    $all = $win.FindAll([System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($el in $all) {
      try {
        if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::ListItem -and
            ($el.Current.Name -eq $name -or $el.Current.Name -eq $base)) { $item = $el; break }
      } catch { }
    }
  } catch { }
  if (-not $item) { Start-Sleep -Milliseconds 300 }
}
if (-not $item) {
  @{ ok = $false; error = "file item not in explorer: $name" } | ConvertTo-Json -Compress
  return
}
foreach ($w in $root.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)) {
  try {
    if ($w.Current.Name -like '*LinkedIn - Brave') {
      [NativeMouse]::ForceForeground(
        [IntPtr]$w.Current.NativeWindowHandle) | Out-Null
      Start-Sleep -Milliseconds 350
    }
  } catch { }
}
try { $win.SetFocus() } catch { }
Start-Sleep -Milliseconds 300
$r = $item.Current.BoundingRectangle
$startX = [int]($r.X + $r.Width / 2)
$startY = [int]($r.Y + $r.Height / 2)
try { $item.SetFocus() } catch { }
Start-Sleep -Milliseconds 300
[NativeMouse]::SetCursorPos($startX, $startY) | Out-Null
Start-Sleep -Milliseconds 250
[NativeMouse]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 400
$steps = 28
for ($i = 1; $i -le $steps; $i++) {
  $x = [int]($startX + ($targetX - $startX) * $i / $steps)
  $y = [int]($startY + ($targetY - $startY) * $i / $steps)
  [NativeMouse]::SetCursorPos($x, $y) | Out-Null
  Start-Sleep -Milliseconds 45
}
Start-Sleep -Milliseconds 500
[NativeMouse]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 800
try {
  $pattern = $null
  if ($win.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$pattern)) {
    $pattern.Close()
  }
} catch { }
@{ ok = $true; from = @($startX, $startY); to = @($targetX, $targetY); file = $name } |
  ConvertTo-Json -Compress
"""


def _drag_file_to(path, x, y):
    import subprocess
    try:
        env = dict(os.environ, DRAG_ARG=json.dumps(
            {"file": path, "x": int(x), "y": int(y)}))
        result = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
             "-Command", "& {\n" + DRAG_PS + "\n}"],
            capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=60, env=env)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 300)}
    out = (result.stdout or "").strip()
    if not out:
        return {"ok": False, "error": _cap_str(result.stderr or "", 300)}
    try:
        return json.loads(out[out.index("{"):], strict=False)
    except ValueError:
        return {"ok": False, "error": _cap_str(out, 300)}


class _ResumeFailure(Exception):
    def __init__(self, error, ring, stop=None):
        super().__init__(error)
        self.error = _cap_str(error, 500)
        self.ring = ring
        self.stop = stop


def resume_swap(files, desktop_fn=None, emit_event=None, runner=None,
                cache_path=None, sleep=time.sleep, clock=time.monotonic,
                wait_timeout=45.0, poll_interval=0.5, launcher=None,
                max_attempts=RESUME_MAX_ATTEMPTS, method="dialog",
                drag_fn=None):
    if desktop_fn is None:
        def desktop_fn(mode, text, value=None, fresh=False):
            return desktop(mode, text, runner=runner,
                           cache_path=cache_path, value=value, fresh=fresh)
    if emit_event is None:
        def emit_event(event):
            print(json.dumps(event, ensure_ascii=False), flush=True)
    if launcher is None:
        launcher = _launch_external_brave
    if drag_fn is None:
        drag_fn = _drag_file_to
    started = clock()
    rings = []
    initial = {"pdfs": [], "on_page": False}
    route = {"name": None, "scope": None, "selectors": None}
    recoveries = []

    def elapsed_ms(since=None):
        return int(round((clock() - (started if since is None else since))
                         * 1000))

    find_cache = {}

    def find(selector, fresh=False):
        if not fresh and selector in find_cache:
            return find_cache[selector]
        result = desktop_fn("find", selector, fresh=fresh)
        result = result if isinstance(result, dict) else {
            "ok": False, "found": [], "total": 0}
        find_cache[selector] = result
        return result

    def invalidate_finds():
        find_cache.clear()

    def names_of(result):
        return [str(item.get("name") or "")
                for item in result.get("found") or []
                if isinstance(item, dict)]

    def total_of(result):
        try:
            return int(result.get("total"))
        except (TypeError, ValueError):
            return len(result.get("found") or [])

    def first_selector(selectors, fresh_first=False):
        for position, selector in enumerate(selectors):
            result = find(selector, fresh=fresh_first and position == 0)
            if total_of(result) > 0:
                return selector, result
        return None, None

    def read_state():
        invalidate_finds()
        selectors = route["selectors"]
        scope = route["scope"]
        upload, upload_result = first_selector(
            selectors["upload"], fresh_first=True)
        upload_rect = None
        if upload_result:
            found = upload_result.get("found") or []
            if found and isinstance(found[0], dict):
                upload_rect = found[0].get("rect")
        heading = bool(upload) or total_of(find(selectors["heading"])) > 0
        pdfs = _resume_pdf_names(names_of(find(selectors["pdfs"])))
        on_page = heading or bool(upload)
        stop = None
        if not on_page:
            for marker in RESUME_STOP_MARKERS:
                result = find(f"{scope}//*[name*='{marker}']")
                stop = _resume_stop_marker(names_of(result))
                if stop:
                    break
        return {"stop": stop, "pdfs": pdfs, "upload": upload,
                "upload_rect": upload_rect,
                "heading": heading, "on_page": on_page}

    def check_stop(state, ring):
        if state.get("stop"):
            raise _ResumeFailure(
                f"stop declared: {state['stop']} surface detected",
                ring, stop=state["stop"])

    def act_selector(selector, label, ring):
        result = desktop_fn("act", selector)
        invalidate_finds()
        if not isinstance(result, dict) or not result.get("ok"):
            error = (result or {}).get("error") or "act failed"
            raise _ResumeFailure(f"{label}: {error}", ring)
        return result

    def try_act_first(selectors, label, ring):
        selector, _ = first_selector(selectors)
        if not selector:
            return False
        act_selector(selector, label, ring)
        return True

    def dialog_selector():
        return first_selector(RESUME_DIALOG_PRESENT_SELECTORS)[0]

    def ensure_modal(ring, reason="open"):
        selectors = route["selectors"]
        deadline = clock() + wait_timeout
        while True:
            state = read_state()
            check_stop(state, ring)
            if state["on_page"]:
                return state
            progressed = False
            for key, label in (("data", "Resumes and application data"),
                               ("preferences", "Preferences"),
                               ("jobs", "Jobs link")):
                if try_act_first(selectors[key], label, ring):
                    progressed = True
                    break
            if clock() >= deadline:
                raise _ResumeFailure(
                    f"timed out reaching resumes modal ({reason})", ring)
            if not progressed:
                sleep(poll_interval)
            else:
                sleep(min(poll_interval, 1.0))

    def surface_present(scope):
        selectors = _resume_selectors(scope)
        for position, key in enumerate(("upload", "jobs")):
            selector, _ = first_selector(
                selectors[key], fresh_first=position == 0)
            if selector:
                return True
        return False

    def pick_route(ring):
        external = _resume_selectors(RESUME_EXTERNAL_SCOPE)
        if surface_present(RESUME_EXTERNAL_SCOPE):
            route.update(name="external", scope=RESUME_EXTERNAL_SCOPE,
                         selectors=external)
            return
        launched = launcher()
        if isinstance(launched, dict) and launched.get("ok"):
            deadline = clock() + wait_timeout
            while clock() < deadline:
                if surface_present(RESUME_EXTERNAL_SCOPE):
                    route.update(name="external",
                                 scope=RESUME_EXTERNAL_SCOPE,
                                 selectors=external)
                    return
                sleep(poll_interval)
        if surface_present(RESUME_EMBEDDED_SCOPE):
            route.update(name="embedded", scope=RESUME_EMBEDDED_SCOPE,
                         selectors=_resume_selectors(RESUME_EMBEDDED_SCOPE))
            return
        error = ""
        if isinstance(launched, dict) and launched.get("error"):
            error = f"; external launch: {launched['error']}"
        raise _ResumeFailure(
            f"no career surface found external or embedded{error}", ring)

    def wait_dialog(ring, timeout):
        deadline = clock() + timeout
        while True:
            selector = first_selector(RESUME_DIALOG_EDIT_SELECTORS)[0]
            if selector:
                return selector
            if clock() >= deadline:
                return None
            sleep(poll_interval)

    def wait_filename(item, ring, timeout):
        deadline = clock() + timeout
        missing_since = None
        while True:
            state = read_state()
            check_stop(state, ring)
            visible = item["filename"].lower() in [
                name.lower() for name in state["pdfs"]]
            if visible and not dialog_selector():
                return state
            if not state["on_page"] and not dialog_selector():
                if missing_since is None:
                    missing_since = clock()
                elif clock() - missing_since >= min(3.0, timeout):
                    return None
            else:
                missing_since = None
            if clock() >= deadline:
                return None
            sleep(poll_interval)

    try:
        validated = _validate_resume_files(files)
    except ValueError as exc:
        return {"ok": False, "error": _cap_str(exc, 500), "ring": 0,
                "rings": rings, "elapsed_ms": elapsed_ms()}
    try:
        pick_route(1)
        state = ensure_modal(1, "initial")
        initial = {"pdfs": state["pdfs"], "on_page": state["on_page"],
                   "route": route["name"]}
        verified = set()
        for ring, item in enumerate(validated, 1):
            ring_started = clock()
            attempts = 0
            ring_recoveries = 0
            method_used = "already-attached"
            while item["filename"].lower() not in verified:
                attempts += 1
                if attempts > max_attempts:
                    raise _ResumeFailure(
                        f"ring {ring} exceeded {max_attempts} attempts",
                        ring)
                state = read_state()
                check_stop(state, ring)
                if not state["on_page"]:
                    ring_recoveries += 1
                    recoveries.append(
                        {"ring": ring, "attempt": attempts,
                         "reason": "modal closed before ring"})
                    state = ensure_modal(ring, "modal closed recovery")
                if item["filename"].lower() in [
                        name.lower() for name in state["pdfs"]]:
                    verified.add(item["filename"].lower())
                    break
                if method == "drop" and attempts == 1 \
                        and not dialog_selector():
                    rect = state.get("upload_rect") or []
                    if len(rect) == 4 and rect[2] > 0 and rect[3] > 0:
                        drop = drag_fn(item["path"],
                                       rect[0] + rect[2] // 2,
                                       rect[1] + rect[3] // 2)
                        if isinstance(drop, dict) and drop.get("ok"):
                            state = wait_filename(item, ring, min(wait_timeout, 20.0))
                            if state is not None:
                                method_used = "drag-and-drop"
                                verified.add(item["filename"].lower())
                                break
                        ring_recoveries += 1
                        recoveries.append(
                            {"ring": ring, "attempt": attempts,
                             "reason": "drag-and-drop did not deliver; "
                                       "dialog route next"})
                        continue
                edit_selector = None
                if dialog_selector():
                    edit_selector = wait_dialog(ring, wait_timeout)
                if not edit_selector:
                    if not state["upload"]:
                        ring_recoveries += 1
                        recoveries.append(
                            {"ring": ring, "attempt": attempts,
                             "reason": "upload control missing"})
                        state = ensure_modal(ring, "upload missing")
                        continue
                    act_selector(state["upload"], "Upload resume", ring)
                    edit_selector = wait_dialog(
                        ring, min(wait_timeout, 20.0))
                if not edit_selector:
                    ring_recoveries += 1
                    recoveries.append(
                        {"ring": ring, "attempt": attempts,
                         "reason": "file dialog did not open"})
                    continue
                result = desktop_fn("set", edit_selector,
                                    value=item["path"])
                invalidate_finds()
                if not isinstance(result, dict) or not (
                        result.get("ok") or result.get("set")):
                    error = (result or {}).get("error") or "set failed"
                    raise _ResumeFailure(f"File name set: {error}", ring)
                if not try_act_first(RESUME_DIALOG_OPEN_SELECTORS,
                                     "Open button", ring):
                    raise _ResumeFailure("Open button not found", ring)
                state = wait_filename(item, ring, wait_timeout)
                if state is None:
                    ring_recoveries += 1
                    recoveries.append(
                        {"ring": ring, "attempt": attempts,
                         "reason": "filename not visible after upload"})
                    continue
                method_used = "file-dialog"
                verified.add(item["filename"].lower())
            done = try_act_first(route["selectors"]["done"], "Done", ring)
            if done:
                sleep(min(poll_interval, 1.0))
                state = ensure_modal(ring, "verify after save")
                if item["filename"].lower() not in [
                        name.lower() for name in state["pdfs"]]:
                    raise _ResumeFailure(
                        "attached resume not visible after save", ring)
            event = {"event": "ring", "ring": ring,
                     "file": item["path"],
                     "filename": item["filename"],
                     "verified": item["filename"],
                     "route": route["name"],
                     "method": method_used,
                     "attempts": attempts,
                     "recoveries": ring_recoveries,
                     "elapsed_ms": elapsed_ms(ring_started)}
            rings.append(event)
            emit_event(event)
        return {"ok": True, "rings": rings,
                "attached": validated[-1]["filename"],
                "initial": initial, "route": route["name"],
                "recoveries": recoveries,
                "elapsed_ms": elapsed_ms()}
    except _ResumeFailure as exc:
        result = {"ok": False, "error": exc.error, "ring": exc.ring,
                  "rings": rings, "initial": initial,
                  "route": route["name"], "recoveries": recoveries,
                  "elapsed_ms": elapsed_ms()}
        if exc.stop:
            result["stop"] = exc.stop
        return result
    except Exception as exc:
        return {"ok": False,
                "error": _cap_str(f"{type(exc).__name__}: {exc}", 500),
                "ring": len(rings) + 1, "rings": rings,
                "route": route["name"], "recoveries": recoveries,
                "elapsed_ms": elapsed_ms()}
