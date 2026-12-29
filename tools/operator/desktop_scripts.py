DESKTOP_PS = r"""
[Console]::OutputEncoding = [Text.Encoding]::UTF8
$OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
function EnsureMouse {
if (-not ('NativeMouse' -as [type])) {
  Add-Type -AssemblyName System.Windows.Forms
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
  [DllImport("user32.dll")] public static extern void keybd_event(byte vk, byte scan, uint flags, IntPtr extra);
  public static void SwitchDesktop(bool right) {
    byte key = right ? (byte)0x27 : (byte)0x25;
    keybd_event(0x5B, 0, 0, IntPtr.Zero);
    keybd_event(0x11, 0, 0, IntPtr.Zero);
    keybd_event(key, 0, 0, IntPtr.Zero);
    System.Threading.Thread.Sleep(120);
    keybd_event(key, 0, 2, IntPtr.Zero);
    keybd_event(0x11, 0, 2, IntPtr.Zero);
    keybd_event(0x5B, 0, 2, IntPtr.Zero);
  }
  [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr hwnd, uint msg, IntPtr w, IntPtr l);
  [DllImport("user32.dll")] public static extern bool SetWindowPos(IntPtr hwnd, IntPtr after, int x, int y, int cx, int cy, uint flags);
  [StructLayout(LayoutKind.Sequential)]
  public struct Rect { public int Left, Top, Right, Bottom; }
  [DllImport("user32.dll")] public static extern bool GetWindowRect(IntPtr hwnd, out Rect rect);
  public static void MoveOffscreen(IntPtr hwnd) {
    Rect rect;
    int width = 1366, height = 727;
    if (GetWindowRect(hwnd, out rect) && rect.Right > rect.Left && rect.Bottom > rect.Top) {
      width = rect.Right - rect.Left;
      height = rect.Bottom - rect.Top;
    }
    ShowWindow(hwnd, 4);
    SetWindowPos(hwnd, IntPtr.Zero, -32000, -32000, width, height, 0x0010);
  }
  [ComImport, Guid("AA509086-5CA9-4C25-8F95-589D3C07B48A")]
  public class VirtualDesktopManager {}
  [ComImport, Guid("A5CD92FF-29BE-454C-8D04-D82879FB3F1B"),
   InterfaceType(ComInterfaceType.InterfaceIsIUnknown)]
  public interface IVirtualDesktopManager {
    [PreserveSig] int IsWindowOnCurrentVirtualDesktop(
      IntPtr topLevelWindow, out int onCurrentDesktop);
    [PreserveSig] int GetWindowDesktopId(
      IntPtr topLevelWindow, out Guid desktopId);
    [PreserveSig] int MoveWindowToDesktop(
      IntPtr topLevelWindow, ref Guid desktopId);
  }
  public static bool OnCurrentDesktop(IntPtr hwnd) {
    try {
      var manager = (IVirtualDesktopManager)new VirtualDesktopManager();
      int onCurrent;
      if (manager.IsWindowOnCurrentVirtualDesktop(
          hwnd, out onCurrent) != 0) return true;
      return onCurrent != 0;
    } catch { return true; }
  }
  public static void HideWindow(IntPtr hwnd) {
    if (OnCurrentDesktop(hwnd)) {
      MoveOffscreen(hwnd);
    } else {
      Rect rect;
      int x = 0, y = 0, width = 1366, height = 727;
      if (GetWindowRect(hwnd, out rect) && rect.Right > rect.Left && rect.Bottom > rect.Top) {
        width = rect.Right - rect.Left;
        height = rect.Bottom - rect.Top;
        if (rect.Left > -10000 && rect.Top > -10000) { x = rect.Left; y = rect.Top; }
      }
      ShowWindow(hwnd, 4);
      SetWindowPos(hwnd, IntPtr.Zero, x, y, width, height, 0x0010);
    }
  }
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr hwnd, uint msg, IntPtr w, string l);
  [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern int GetWindowText(IntPtr hwnd, System.Text.StringBuilder s, int n);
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
}
function RestoreForeground($previous) {
  try {
    if ($previous -and $previous -ne [IntPtr]::Zero) {
      [NativeMouse]::ForceForeground([IntPtr]$previous) | Out-Null
    }
  } catch { }
}
function FocusTopWindow($el) {
  EnsureMouse
  try {
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $current = $el
    while ($true) {
      $parent = $walker.GetParent($current)
      if ($null -eq $parent) { break }
      if ([System.Windows.Automation.Automation]::Compare($parent, $rootEl)) { break }
      $current = $parent
    }
    $hwnd = $current.Current.NativeWindowHandle
    if ($hwnd -ne 0) {
      [NativeMouse]::HideWindow([IntPtr]$hwnd)
    }
  } catch { }
}
function ClickElement($el) {
  EnsureMouse
  try {
    $pattern = $null
    if ($el.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
      $pattern.Invoke(); Start-Sleep -Milliseconds 400; return $true
    }
    if ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
      $pattern.Select(); Start-Sleep -Milliseconds 400; return $true
    }
    if ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
      $pattern.Toggle(); Start-Sleep -Milliseconds 400; return $true
    }
    if (TryLegacyDefault $el) { Start-Sleep -Milliseconds 400; return $true }
    return $false
  } catch { return $false }
}
function EscapeSendKeys($text) {
  return ($text -replace '([+^%~(){}[\]])', '{$1}')
}
function TypeIntoElement($el, $value) {
  EnsureMouse
  try {
    $hwnd = $el.Current.NativeWindowHandle
    if ($hwnd -ne 0) {
      [NativeMouse]::SendMessage([IntPtr]$hwnd, 0x000C, [IntPtr]::Zero, [string]$value) | Out-Null
      Start-Sleep -Milliseconds 250
      return $true
    }
    FocusTopWindow $el
    $walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
    $rootEl = [System.Windows.Automation.AutomationElement]::RootElement
    $current = $el
    while ($true) {
      $parent = $walker.GetParent($current)
      if ($null -eq $parent) { break }
      if ([System.Windows.Automation.Automation]::Compare($parent, $rootEl)) { break }
      $current = $parent
    }
    $top = [IntPtr]$current.Current.NativeWindowHandle
    if ($top -eq [IntPtr]::Zero) { return $false }
    [NativeMouse]::PostMessage($top, 0x0100, [IntPtr]0x41, [IntPtr]0x1E0001) | Out-Null
    foreach ($ch in ([string]$value).ToCharArray()) {
      [NativeMouse]::PostMessage($top, 0x0102, [IntPtr][int]$ch, [IntPtr]1) | Out-Null
      Start-Sleep -Milliseconds 15
    }
    Start-Sleep -Milliseconds 300
    return $true
  } catch { return $false }
}
function LegacyValue($el) {
  $pattern = $null
  try {
    if ($el.TryGetCurrentPattern(
        [System.Windows.Automation.LegacyIAccessiblePattern]::Pattern,
        [ref]$pattern)) { return $pattern.Current.Value }
  } catch { }
  return $null
}
$root = [System.Windows.Automation.AutomationElement]::RootElement
$walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
$script:NodeCount = 0
$script:DeadCount = 0
$script:Truncated = $false
$script:MaxNodes = 4000
$script:MaxDepth = 14
function RoleOf($el) {
  try { return $el.Current.ControlType.ProgrammaticName.Replace('ControlType.','').ToLower() } catch { return 'element' }
}
function Info($el) {
  $r = $el.Current.BoundingRectangle
  return @{ role = (RoleOf $el); name = $el.Current.Name; class = $el.Current.ClassName;
            rect = @([int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height);
            enabled = $el.Current.IsEnabled; offscreen = $el.Current.IsOffscreen }
}
function ChildrenOf($el) {
  $children = New-Object System.Collections.ArrayList
  try {
    $child = $walker.GetFirstChild($el)
    while ($null -ne $child) {
      [void]$children.Add($child)
      try { $child = $walker.GetNextSibling($child) } catch { $script:DeadCount++; break }
    }
  } catch { $script:DeadCount++ }
  return ,$children
}
function BuildNode($el, $path, $depth) {
  if ($script:NodeCount -ge $script:MaxNodes) { $script:Truncated = $true; return $null }
  try {
    $info = Info $el
  } catch { $script:DeadCount++; return $null }
  $script:NodeCount++
  $runtimeId = ''
  try { $runtimeId = ($el.GetRuntimeId() -join '.') } catch { }
  $childNodes = New-Object System.Collections.ArrayList
  if ($depth -lt $script:MaxDepth) {
    $children = ChildrenOf $el
    for ($i = 0; $i -lt $children.Count; $i++) {
      $childPath = if ($path -eq '') { "$i" } else { "$path/$i" }
      $node = BuildNode $children[$i] $childPath ($depth + 1)
      if ($null -ne $node) { [void]$childNodes.Add($node) }
      if ($script:NodeCount -ge $script:MaxNodes) { break }
    }
  } elseif ((ChildrenOf $el).Count -gt 0) {
    $script:Truncated = $true
  }
  $info['path'] = $path
  $info['runtimeId'] = $runtimeId
  $info['children'] = @($childNodes)
  return $info
}
function ResolveRequest($request) {
  $el = $root
  $dead = $false
  $stale = $false
  if ($request.path -ne '') {
    foreach ($segment in ($request.path -split '/')) {
      $children = ChildrenOf $el
      $index = [int]$segment
      if ($index -ge $children.Count) { $dead = $true; break }
      $el = $children[$index]
    }
  }
  if (-not $dead -and $request.name) {
    try {
      if ($el.Current.Name -ne $request.name) { $stale = $true }
    } catch { $dead = $true }
  }
  if (-not $dead -and -not $stale -and $request.runtimeId) {
    $runtimeId = ''
    try { $runtimeId = ($el.GetRuntimeId() -join '.') } catch { }
    if ($runtimeId -and $runtimeId -ne $request.runtimeId) { $stale = $true }
  }
  return @{ el = $el; dead = $dead; stale = $stale }
}
function TryLegacyDefault($el) {
  $pattern = $null
  try {
    if ($el.TryGetCurrentPattern(
        [System.Windows.Automation.LegacyIAccessiblePattern]::Pattern,
        [ref]$pattern) -and $pattern.Current.DefaultAction) {
      $pattern.DoDefaultAction()
      return $true
    }
  } catch { }
  return $false
}

function SelectJobWindow($windowName, $rescore) {
  $script:JobWindowNodes = $null
  $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  $matching = @()
  foreach ($w in $wins) {
    try {
      if ($w.Current.Name -like "*$windowName*") { $matching += $w }
    } catch { }
  }
  $cachePath = Join-Path $env:TEMP 'job-window.txt'
  if (Test-Path $cachePath) {
    try {
      $cachedHwnd = [int64](Get-Content $cachePath -Raw).Trim()
      $already = $false
      foreach ($w in $matching) {
        if ($w.Current.NativeWindowHandle -eq $cachedHwnd) {
          $already = $true
        }
      }
      if (-not $already -and $cachedHwnd -ne 0) {
        $cachedWin = [System.Windows.Automation.AutomationElement]::
          FromHandle([IntPtr]$cachedHwnd)
        if ($cachedWin.Current.Name -like "*$windowName*") {
          $matching += $cachedWin
        }
      }
    } catch { }
  }
  if ($matching.Count -eq 0) { return $null }
  if (-not $rescore -and (Test-Path $cachePath)) {
    try {
      $cached = [int64](Get-Content $cachePath -Raw).Trim()
      foreach ($w in $matching) {
        if ($w.Current.NativeWindowHandle -eq $cached) {
          $script:JobWindowNodes = $w.FindAll(
            [System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.Condition]::TrueCondition)
          return $w
        }
      }
    } catch { }
  }
  $best = $null; $bestScore = -1; $bestNodes = $null
  $cachedHwndValue = 0
  if (Test-Path $cachePath) {
    try {
      $cachedHwndValue = [int64](Get-Content $cachePath -Raw).Trim()
    } catch { }
  }
  foreach ($w in $matching) {
    try {
      $all = $w.FindAll([System.Windows.Automation.TreeScope]::Descendants,
        [System.Windows.Automation.Condition]::TrueCondition)
      $score = 0
      EnsureMouse
      if ($w.Current.NativeWindowHandle -eq $cachedHwndValue) {
        $score += 5000
      }
      if (-not [NativeMouse]::OnCurrentDesktop(
          [IntPtr]$w.Current.NativeWindowHandle)) { $score += 1000 }
      foreach ($el in $all) {
        try {
          $name = [string]$el.Current.Name
          if ($name -eq 'All filters') { $score += 50 }
          elseif ($name -eq 'Jobs filters') { $score += 60 }
          elseif ($name -eq 'Show results') { $score += 40 }
          elseif ($name -eq 'Submit application') { $score += 80 }
          elseif ($name -like '*Application sent*') { $score += 80 }
          elseif ($name -match '^\d+ results$') { $score += 40 }
          elseif ($name -like 'Filter by *') { $score += 10 }
          elseif ($name -eq 'Easy Apply') { $score += 15 }
          elseif ($name -eq 'Describe the job you want') { $score += 10 }
          elseif ($name -like 'Dismiss * job') { $score += 5 }
        } catch { }
      }
      if ($score -gt $bestScore) {
        $best = $w; $bestScore = $score; $bestNodes = $all
      }
    } catch { }
  }
  if ($best) {
    EnsureMouse
    try {
      [NativeMouse]::HideWindow(
        [IntPtr]$best.Current.NativeWindowHandle)
    } catch { }
    $script:JobWindowNodes = $bestNodes
    try {
      Set-Content -Path $cachePath -Value $best.Current.NativeWindowHandle `
        -Encoding ascii -NoNewline
    } catch { }
  }
  return $best
}
$mode = $args[0]
$text = $env:DESKTOP_ARG
if ($null -eq $text) { $text = $args[1] }
if ($mode -eq 'list') {
  $windows = @()
  $children = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($child in $children) {
    try {
      if ($child.Current.Name) { $windows += (Info $child) }
    } catch { $script:DeadCount++ }
  }
  @{ windows = $windows; dead = $script:DeadCount } | ConvertTo-Json -Depth 4 -Compress
} elseif ($mode -eq 'windows') {
  $windows = @()
  $children = ChildrenOf $root
  for ($i = 0; $i -lt $children.Count; $i++) {
    try {
      $info = Info $children[$i]
      $info['path'] = "$i"
      $info['index'] = $i
      try { $info['runtimeId'] = ($children[$i].GetRuntimeId() -join '.') } catch { $info['runtimeId'] = '' }
      $info['childCount'] = 0
      $windows += $info
    } catch { $script:DeadCount++ }
  }
  @{ windows = $windows; dead = $script:DeadCount } | ConvertTo-Json -Depth 4 -Compress
} elseif ($mode -eq 'branch') {
  $request = ConvertFrom-Json $text
  $children = ChildrenOf $root
  $index = [int]$request.index
  if ($index -lt 0 -or $index -ge $children.Count) {
    @{ ok = $false; dead = $true; error = 'window died before branch collection' } |
      ConvertTo-Json -Depth 4 -Compress
  } else {
    $el = $children[$index]
    $runtimeId = ''
    try { $runtimeId = ($el.GetRuntimeId() -join '.') } catch { }
    if ($request.runtimeId -and $runtimeId -and $request.runtimeId -ne $runtimeId) {
      @{ ok = $false; stale = $true; error = 'window changed before branch collection' } |
        ConvertTo-Json -Depth 4 -Compress
    } else {
      if ($request.maxNodes) { $script:MaxNodes = [int]$request.maxNodes }
      if ($request.maxDepth) { $script:MaxDepth = [int]$request.maxDepth }
      $tree = BuildNode $el "$index" 1
      @{ tree = $tree; nodes = $script:NodeCount; dead = $script:DeadCount;
         truncated = $script:Truncated; index = $index;
         maxDepth = $script:MaxDepth } |
        ConvertTo-Json -Depth 80 -Compress
    }
  }
} elseif ($mode -eq 'branches') {
  $request = ConvertFrom-Json $text
  $children = ChildrenOf $root
  $results = @()
  $spent = 0
  foreach ($item in $request.requests) {
    $index = [int]$item.index
    if ($index -lt 0 -or $index -ge $children.Count) {
      $results += @{ index = $index; dead = 1; truncated = $true;
                     error = 'window died before branch collection' }
      continue
    }
    $el = $children[$index]
    $runtimeId = ''
    try { $runtimeId = ($el.GetRuntimeId() -join '.') } catch { }
    if ($item.runtimeId -and $runtimeId -and $item.runtimeId -ne $runtimeId) {
      $results += @{ index = $index; stale = $true; truncated = $true;
                     error = 'window changed before branch collection' }
      continue
    }
    $remaining = [int]$request.budget - $spent
    if ($remaining -le 0) {
      $results += @{ index = $index; skipped = $true; truncated = $true;
                     nodes = 0; dead = 0 }
      continue
    }
    $script:NodeCount = 0
    $script:DeadCount = 0
    $script:Truncated = $false
    $cap = [int]$request.branchCap
    if ($item.maxNodes) { $cap = [int]$item.maxNodes }
    $script:MaxNodes = [Math]::Min($cap, $remaining)
    $script:MaxDepth = 14
    if ($item.maxDepth) { $script:MaxDepth = [int]$item.maxDepth }
    $tree = BuildNode $el "$index" 1
    $spent += $script:NodeCount
    $results += @{ index = $index; tree = $tree; nodes = $script:NodeCount;
                   dead = $script:DeadCount; truncated = $script:Truncated;
                   maxDepth = $script:MaxDepth }
  }
  @{ branches = $results } | ConvertTo-Json -Depth 80 -Compress
} elseif ($mode -eq 'tree') {
  if ($text) {
    try {
      $request = ConvertFrom-Json $text
      if ($request.maxNodes) { $script:MaxNodes = [int]$request.maxNodes }
      if ($request.maxDepth) { $script:MaxDepth = [int]$request.maxDepth }
    } catch { }
  }
  $tree = BuildNode $root '' 0
  @{ tree = $tree; nodes = $script:NodeCount; dead = $script:DeadCount;
     truncated = $script:Truncated; maxDepth = $script:MaxDepth } |
    ConvertTo-Json -Depth 80 -Compress
} elseif ($mode -eq 'act_path' -or $mode -eq 'set_path') {
  $request = ConvertFrom-Json $text
  $resolved = ResolveRequest $request
  $el = $resolved.el
  $dead = $resolved.dead
  $stale = $resolved.stale
  if ($dead -or $stale) {
    @{ ok = $false; acted = $false; set = $false; dead = $dead;
       stale = $stale;
       error = $(if ($dead) { 'element died before act' } else { 'element changed before act' }) } |
      ConvertTo-Json -Depth 4 -Compress
  } elseif ($mode -eq 'set_path') {
    $before = $null
    try { $before = Info $el } catch { $dead = $true }
    $isSet = $false
    $patternName = 'none'
    $readBack = $null
    $readName = $null
    $pattern = $null
    try {
      if ($el.TryGetCurrentPattern(
          [System.Windows.Automation.ValuePattern]::Pattern,
          [ref]$pattern) -and -not $pattern.Current.IsReadOnly) {
        $pattern.SetValue([string]$request.value)
        $isSet = $true
        $patternName = 'value'
        try { $readBack = $pattern.Current.Value } catch { }
      }
    } catch { $dead = $true }
    if (-not $isSet -and -not $dead -and (TypeIntoElement $el $request.value)) {
      $isSet = $true
      $patternName = 'type'
    }
    Start-Sleep -Milliseconds 200
    try { $readName = $el.Current.Name } catch { }
    if ($null -eq $readBack) {
      try {
        $pattern = $null
        if ($el.TryGetCurrentPattern(
            [System.Windows.Automation.ValuePattern]::Pattern,
            [ref]$pattern)) { $readBack = $pattern.Current.Value }
      } catch { }
    }
    if ($null -eq $readBack -or $readBack -eq '') {
      $legacy = LegacyValue $el
      if ($legacy) { $readBack = $legacy }
    }
    if (($null -eq $readBack -or $readBack -eq '') -and $el.Current.NativeWindowHandle -ne 0) {
      $sb = New-Object Text.StringBuilder 1024
      [NativeMouse]::GetWindowText([IntPtr]$el.Current.NativeWindowHandle, $sb, 1024) | Out-Null
      if ($sb.Length -gt 0) { $readBack = $sb.ToString() }
    }
    $verified = ($null -ne $readBack -and $readBack -eq [string]$request.value) -or
      ($null -ne $readName -and $readName -eq [string]$request.value)
    @{ ok = ($isSet -and $verified); set = $isSet; acted = $isSet;
       dead = $dead;
       stale = $false; pattern = $patternName; value = $readBack;
       name = $readName; verified = [bool]$verified; before = $before } |
      ConvertTo-Json -Depth 4 -Compress
  } else {
    $before = $null
    try { $before = Info $el } catch { $dead = $true }
    $acted = $false
    $patternName = 'none'
    $pattern = $null
    try {
      if ($el.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
        $pattern.Invoke(); $acted = $true; $patternName = 'invoke'
      } elseif ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
        $pattern.Select(); $acted = $true; $patternName = 'select'
      } elseif ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
        $pattern.Toggle(); $acted = $true; $patternName = 'toggle'
      }
    } catch { $dead = $true }
    if (-not $acted -and -not $dead -and (TryLegacyDefault $el)) {
      $acted = $true; $patternName = 'legacy'
    }
    if (-not $acted -and -not $dead -and (ClickElement $el)) {
      $acted = $true; $patternName = 'mouse'
    }
    Start-Sleep -Milliseconds 600
    @{ ok = $acted; acted = $acted; dead = $dead; stale = $false;
       pattern = $patternName; before = $before } | ConvertTo-Json -Depth 4 -Compress
  }
} elseif ($mode -eq 'wake') {
  EnsureMouse
  $request = $null
  try { $request = ConvertFrom-Json $text } catch { }
  $hwnd = [IntPtr]::Zero
  if ($request -and $request.hwnd) { $hwnd = [IntPtr][int64]$request.hwnd }
  if ($hwnd -eq [IntPtr]::Zero -or
      [NativeMouse]::OnCurrentDesktop($hwnd)) {
    @{ ok = $false; woke = $false; error = 'window on current desktop' } |
      ConvertTo-Json -Depth 4 -Compress
  } else {
    $previousForeground = [NativeMouse]::GetForegroundWindow()
    $watch = [Diagnostics.Stopwatch]::StartNew()
    [NativeMouse]::SwitchDesktop($true)
    Start-Sleep -Milliseconds 700
    $nodes = 0
    if ([NativeMouse]::OnCurrentDesktop($hwnd)) {
      [NativeMouse]::ForceForeground($hwnd) | Out-Null
      $win = [System.Windows.Automation.AutomationElement]::FromHandle($hwnd)
      for ($i = 0; $i -lt 10; $i++) {
        Start-Sleep -Milliseconds 600
        try {
          $nodes = $win.FindAll(
            [System.Windows.Automation.TreeScope]::Descendants,
            [System.Windows.Automation.Condition]::TrueCondition).Count
        } catch { $nodes = 0 }
        if ($nodes -gt 200) { break }
      }
      [NativeMouse]::SwitchDesktop($false)
    } else {
      [NativeMouse]::SwitchDesktop($false)
    }
    Start-Sleep -Milliseconds 700
    RestoreForeground $previousForeground
    Start-Sleep -Milliseconds 300
    @{ ok = ($nodes -gt 200); woke = $true; nodes = $nodes;
       foreground = [int64][NativeMouse]::GetForegroundWindow();
       expected = [int64]$previousForeground;
       elapsed_ms = $watch.ElapsedMilliseconds } |
      ConvertTo-Json -Depth 4 -Compress
  }
} elseif ($mode -eq 'snapshot' -or $mode -eq 'act_name' -or $mode -eq 'set_name' -or $mode -eq 'click_name') {
  $request = $null
  EnsureMouse
  $previousForeground = [NativeMouse]::GetForegroundWindow()
  try { $request = ConvertFrom-Json $text } catch { }
  $windowName = if ($request -and $request.window) { [string]$request.window } else { [string]$text }
  $win = SelectJobWindow $windowName ($mode -eq 'snapshot')
  if (-not $win) {
    @{ ok = $false; error = 'window not found'; nodes = @() } |
      ConvertTo-Json -Depth 4 -Compress
  } elseif ($mode -eq 'snapshot') {
    $nodes = @()
    $all = $script:JobWindowNodes
    foreach ($el in $all) {
      try {
        $r = $el.Current.BoundingRectangle
        $checked = $null; $pattern = $null
        try {
          if ($el.TryGetCurrentPattern(
              [System.Windows.Automation.TogglePattern]::Pattern,
              [ref]$pattern)) {
            $checked = ($pattern.Current.ToggleState -eq
              [System.Windows.Automation.ToggleState]::On)
          } elseif ($el.TryGetCurrentPattern(
              [System.Windows.Automation.SelectionItemPattern]::Pattern,
              [ref]$pattern)) {
            $checked = $pattern.Current.IsSelected
          }
        } catch { }
        $nodes += @{ role = (RoleOf $el); name = $el.Current.Name;
          rect = @([int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height);
          enabled = $el.Current.IsEnabled;
          offscreen = $el.Current.IsOffscreen; checked = $checked }
      } catch { $script:DeadCount++ }
    }
    @{ ok = $true; window = $win.Current.Name;
       hwnd = $win.Current.NativeWindowHandle; nodes = $nodes;
       dead = $script:DeadCount } | ConvertTo-Json -Depth 6 -Compress
  } else {
    $target = $null
    $fallback = $null
    $all = $script:JobWindowNodes
    foreach ($el in $all) {
      try {
        if ($el.Current.Name -eq [string]$request.name -and
            (-not $request.role -or
             (RoleOf $el) -eq [string]$request.role)) {
          if ($null -eq $fallback) { $fallback = $el }
          if ($el.Current.IsEnabled -and
              -not $el.Current.IsOffscreen) {
            $target = $el; break
          }
        }
      } catch { }
    }
    if ($null -eq $target) { $target = $fallback }
    if (-not $target) {
      @{ ok = $false; acted = $false; set = $false; dead = $true;
         error = 'element not found by name' } |
        ConvertTo-Json -Depth 4 -Compress
    } elseif ($mode -eq 'set_name') {
      FocusTopWindow $target
      $isSet = $false; $patternName = 'none'; $readBack = $null; $pattern = $null
      try {
        if ($target.TryGetCurrentPattern(
            [System.Windows.Automation.ValuePattern]::Pattern,
            [ref]$pattern) -and -not $pattern.Current.IsReadOnly) {
          $pattern.SetValue([string]$request.value)
          $isSet = $true; $patternName = 'value'
          try { $readBack = $pattern.Current.Value } catch { }
        }
      } catch { }
      if (-not $isSet -and (TypeIntoElement $target $request.value)) {
        $isSet = $true; $patternName = 'type'
      }
      Start-Sleep -Milliseconds 200
      $verified = ($readBack -eq [string]$request.value)
      RestoreForeground $previousForeground
      @{ ok = $isSet; set = $isSet; acted = $isSet; pattern = $patternName;
         value = $readBack; verified = [bool]$verified } |
        ConvertTo-Json -Depth 4 -Compress
    } elseif ($mode -eq 'click_name') {
      FocusTopWindow $target
      Start-Sleep -Milliseconds 300
      $acted = ClickElement $target
      Start-Sleep -Milliseconds 600
      RestoreForeground $previousForeground
      @{ ok = $acted; acted = $acted; pattern = 'mouse' } |
        ConvertTo-Json -Depth 4 -Compress
    } else {
      $acted = $false; $patternName = 'none'; $pattern = $null
      try {
        if ($target.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
          $pattern.Invoke(); $acted = $true; $patternName = 'invoke'
        } elseif ($target.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
          $pattern.Select(); $acted = $true; $patternName = 'select'
        } elseif ($target.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
          $pattern.Toggle(); $acted = $true; $patternName = 'toggle'
        }
      } catch { }
      if (-not $acted -and (TryLegacyDefault $target)) {
        $acted = $true; $patternName = 'legacy'
      }
      if (-not $acted -and (ClickElement $target)) {
        $acted = $true; $patternName = 'mouse'
      }
      Start-Sleep -Milliseconds 400
      RestoreForeground $previousForeground
      @{ ok = $acted; acted = $acted; pattern = $patternName } |
        ConvertTo-Json -Depth 4 -Compress
    }
  }
} elseif ($mode -eq 'click_xy') {
  EnsureMouse
  $request = ConvertFrom-Json $text
  if ($request.hwnd) {
    [NativeMouse]::ForceForeground([IntPtr][int64]$request.hwnd) | Out-Null
    Start-Sleep -Milliseconds 250
  }
  [NativeMouse]::SetCursorPos([int]$request.x, [int]$request.y) | Out-Null
  Start-Sleep -Milliseconds 100
  [NativeMouse]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
  Start-Sleep -Milliseconds 60
  [NativeMouse]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
  Start-Sleep -Milliseconds 400
  @{ ok = $true; acted = $true; pattern = 'mouse_xy' } |
    ConvertTo-Json -Depth 4 -Compress
} elseif ($mode -eq 'press_enter') {
  EnsureMouse
  $win = SelectJobWindow 'LinkedIn - Brave' $false
  if ($win) {
    $top = [IntPtr]$win.Current.NativeWindowHandle
    [NativeMouse]::HideWindow($top)
    [NativeMouse]::PostMessage($top, 0x0100, [IntPtr]0x0D, [IntPtr]0x1C0001) | Out-Null
    [NativeMouse]::PostMessage($top, 0x0101, [IntPtr]0x0D, [IntPtr]0xC01C0001) | Out-Null
  }
  Start-Sleep -Milliseconds 600
  @{ ok = $true; pressed = 'enter' } | ConvertTo-Json -Depth 4 -Compress
} else {
  $cond = New-Object System.Windows.Automation.PropertyCondition(
    [System.Windows.Automation.AutomationElement]::NameProperty, $text,
    [System.Windows.Automation.PropertyConditionFlags]::IgnoreCase)
  $found = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
  if ($found.Count -eq 0) {
    $all = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition)
    $matches = @()
    foreach ($el in $all) {
      try {
        if ($el.Current.Name -and $el.Current.Name.ToLower().Contains($text.ToLower())) {
          $matches += (Info $el)
          if ($matches.Count -ge 5) { break }
        }
      } catch { $script:DeadCount++ }
    }
    @{ found = $matches } | ConvertTo-Json -Depth 4 -Compress
  } elseif ($mode -eq 'find') {
    $matches = @()
    foreach ($el in $found) {
      try { $matches += (Info $el) } catch { $script:DeadCount++ }
    }
    @{ found = $matches } | ConvertTo-Json -Depth 4 -Compress
  } else {
    $el = $found[0]
    $before = Info $el
    $acted = $false
    $pattern = $null
    if ($el.TryGetCurrentPattern([System.Windows.Automation.InvokePattern]::Pattern, [ref]$pattern)) {
      $pattern.Invoke(); $acted = $true
    } elseif ($el.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
      $pattern.Select(); $acted = $true
    } elseif ($el.TryGetCurrentPattern([System.Windows.Automation.TogglePattern]::Pattern, [ref]$pattern)) {
      $pattern.Toggle(); $acted = $true
    } elseif (TryLegacyDefault $el) {
      $acted = $true
    }
    Start-Sleep -Milliseconds 600
    $still = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
    @{ ok = $acted; acted = $before; remaining = $still.Count } | ConvertTo-Json -Depth 4 -Compress
  }
}
"""

DESKTOP_ROLE_MAP = {
    "button": "button", "calendar": "datetime", "checkbox": "checkbox",
    "combobox": "combobox", "custom": "element", "datagrid": "table",
    "dataitem": "row", "document": "text", "edit": "text",
    "group": "container", "header": "container", "headeritem": "column",
    "hyperlink": "link", "image": "picture", "list": "list",
    "listitem": "listitem", "menu": "contextmenu", "menubar": "menubar",
    "menuitem": "menuitem", "pane": "container",
    "progressbar": "progressbar", "radiobutton": "radiobutton",
    "scrollbar": "scrollbar", "separator": "separator",
    "slider": "slider", "spinner": "numberpicker",
    "splitbutton": "button", "statusbar": "statusbar",
    "tab": "tabpagelist", "tabitem": "tabpage", "table": "table",
    "text": "text", "thumb": "grip", "titlebar": "tittlebar",
    "toolbar": "toolbar", "tooltip": "tooltip", "tree": "tree",
    "treeitem": "treeiem", "window": "form",
}


CLICK_XY_PS = r"""
[Console]::OutputEncoding = [Text.Encoding]::UTF8
Add-Type -AssemblyName System.Windows.Forms
Add-Type @'
using System;
using System.Runtime.InteropServices;
public static class NativeClick {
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
$request = ConvertFrom-Json $env:DESKTOP_ARG
if ($request.hwnd) {
  [NativeClick]::ForceForeground([IntPtr][int64]$request.hwnd) | Out-Null
  Start-Sleep -Milliseconds 200
}
[NativeClick]::SetCursorPos([int]$request.x, [int]$request.y) | Out-Null
Start-Sleep -Milliseconds 80
[NativeClick]::mouse_event(0x0002, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 50
[NativeClick]::mouse_event(0x0004, 0, 0, 0, [IntPtr]::Zero)
Start-Sleep -Milliseconds 350
@{ ok = $true; acted = $true; pattern = 'mouse_xy' } |
  ConvertTo-Json -Depth 4 -Compress
"""
