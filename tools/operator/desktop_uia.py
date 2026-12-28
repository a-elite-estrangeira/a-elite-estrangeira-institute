from __future__ import annotations

import copy
import hashlib
import json
import math
import re
import tempfile
import time

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import PhaseLog, _as_list, _cap_str


DESKTOP_ACT_MAX_ATTEMPTS = 3
DESKTOP_MAX_NODES = 4000
DESKTOP_BRANCH_MAX_NODES = 1500
DESKTOP_MAX_DEPTH = 14
DESKTOP_SCOPED_MAX_DEPTH = 24
DESKTOP_MAX_FOUND = 50
DESKTOP_CACHE_TTL_DEFAULT = 30.0
DESKTOP_CACHE_MAX_BYTES = 8 * 1024 * 1024
_DESKTOP_BRANCH_CACHE = {}




def _catalog_module():
    import element_catalog
    return element_catalog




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


def _run_desktop_ps(mode, arg=""):
    import subprocess
    try:
        env = dict(os.environ, DESKTOP_ARG=arg)
        script = CLICK_XY_PS if mode == "click_xy" else (
            "& {\n" + DESKTOP_PS + "\n} " + mode)
        result = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
             "-Command", script],
            capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60,
            env=env)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 500)}
    out = (result.stdout or "").strip()
    if not out:
        return {"ok": False, "error": _cap_str(result.stderr or "", 500)}
    try:
        return json.loads(out[out.index("{"):], strict=False)
    except ValueError as exc:
        return {"ok": False,
                "error": _cap_str(
                    f"json parse {exc} len={len(out)} "
                    f"head={out[:200]} tail={out[-300:]}", 900)}




def _normalize_desktop_node(raw, stats):
    if not isinstance(raw, dict):
        return None
    stats["nodes"] += 1
    raw_type = str(raw.get("role") or raw.get("type") or "element").lower()
    role = DESKTOP_ROLE_MAP.get(raw_type, raw_type)
    if raw.get("path") == "" and raw_type == "element":
        role = "desktop"
    enabled = bool(raw.get("enabled"))
    offscreen = bool(raw.get("offscreen"))
    children = []
    for child in _as_list(raw.get("children")):
        node = _normalize_desktop_node(child, stats)
        if node is not None:
            children.append(node)
    return {
        "type": role,
        "role": role,
        "rawType": raw_type,
        "name": _cap_str(raw.get("name") or "", 500),
        "class": _cap_str(raw.get("class") or "", 200),
        "rect": raw.get("rect") if isinstance(raw.get("rect"), list)
        else [0, 0, 0, 0],
        "enabled": enabled,
        "offscreen": offscreen,
        "checked": raw.get("checked"),
        "path": str(raw.get("path") or ""),
        "runtimeId": str(raw.get("runtimeId") or ""),
        "attributes": {
            "class": _cap_str(raw.get("class") or "", 200),
            "rawType": raw_type,
            "enabled": "true" if enabled else "false",
            "offscreen": "true" if offscreen else "false",
            "path": str(raw.get("path") or ""),
        },
        "children": children,
    }


def _public_desktop_node(node):
    return {key: node.get(key) for key in
            ("role", "type", "rawType", "name", "class", "rect",
             "enabled", "offscreen", "checked", "path")}


def _walk_desktop_nodes(node):
    yield node
    for child in node.get("children") or []:
        yield from _walk_desktop_nodes(child)


def _looks_like_desktop_selector(text):
    stripped = (text or "").strip()
    return bool(
        stripped.startswith(("/", "."))
        or "::" in stripped
        or re.match(r"^[A-Za-z][\w .-]*\[", stripped))


def _desktop_plan(text, catalog):
    if _looks_like_desktop_selector(text):
        steps = catalog.parse_selector(text)
        window_hint = None
        element_hints = []
        for position, step in enumerate(steps):
            for attr, op, expected in step.predicates:
                if attr.lower() != "name" or not expected:
                    continue
                if step.node_type == "form" and position == 0 \
                        and step.axis in ("descendant-or-self", "child"):
                    window_hint = (expected, op)
                else:
                    element_hints.append(expected)
        escapes = False
        for position, step in enumerate(steps):
            if step.axis in ("following-sibling", "preceding-sibling"):
                escapes = True
            if step.axis in ("parent", "ancestor", "ancestor-or-self") \
                    and any(later.axis in ("child", "descendant",
                                           "descendant-or-self")
                            for later in steps[position + 1:]):
                escapes = True
        return {"mode": "selector", "selector": text,
                "axes": [step.axis for step in steps],
                "windowHint": window_hint, "elementHints": element_hints,
                "escapesBranch": escapes}
    return {"mode": "name", "selector": None, "axes": ["descendant-or-self"],
            "windowHint": None, "elementHints": [text] if text else [],
            "escapesBranch": False}


def _desktop_matches(shadow, root, plan, text):
    if plan["mode"] == "selector":
        matches = shadow.query(plan["selector"])
        repeat = shadow.query(plan["selector"])
        if [node.get("path") for node in matches] != \
                [node.get("path") for node in repeat]:
            raise ValueError("shadow cache returned a different result")
        return matches
    lowered = text.lower()
    if "'" not in text:
        candidates = shadow.query(f"//*[name*='{text}']")
    elif '"' not in text:
        candidates = shadow.query(f'//*[name*="{text}"]')
    else:
        candidates = [node for node in _walk_desktop_nodes(root)
                      if lowered in str(node.get("name") or "").lower()]
    exact = [node for node in candidates
             if str(node.get("name") or "").lower() == lowered]
    return exact if exact else candidates[:5]


def _collect_desktop_shadow(runner, catalog, shadow, phases, label,
                            max_depth=DESKTOP_MAX_DEPTH):
    request = json.dumps({"maxDepth": max_depth,
                          "maxNodes": DESKTOP_MAX_NODES}) \
        if max_depth > DESKTOP_MAX_DEPTH else ""
    collected = runner("tree", request)
    if not isinstance(collected, dict) or not collected.get("tree"):
        error = (collected or {}).get("error", "no desktop tree collected")
        phases.record("Collection", False, f"{label}: {error}")
        return None, None, {"error": _cap_str(error, 500)}
    phases.record(
        "Collection", True,
        f"{label}: {collected.get('nodes', '?')} nodes, "
        f"{collected.get('dead', 0)} dead skipped",
        truncated=bool(collected.get("truncated")),
        dead=int(collected.get("dead") or 0))
    stats = {"nodes": 0}
    root = _normalize_desktop_node(collected["tree"], stats)
    if root is None or stats["nodes"] == 0:
        phases.record("Processing", False, f"{label}: empty tree")
        return None, None, {"error": "empty desktop tree"}
    if shadow is None:
        shadow = catalog.ShadowTree(root)
    else:
        shadow.update(root)
    phases.record(
        "Processing", True,
        f"{label}: normalized {stats['nodes']} nodes into shadow tree "
        f"v{shadow.version}",
        nodes=stats["nodes"], shadowVersion=shadow.version,
        truncated=bool(collected.get("truncated")))
    info = {"nodes": stats["nodes"],
            "dead": int(collected.get("dead") or 0),
            "truncated": bool(collected.get("truncated"))}
    return shadow, root, info


def _desktop_cache_ttl():
    raw = os.environ.get("DESKTOP_CACHE_TTL", "")
    if not raw:
        return DESKTOP_CACHE_TTL_DEFAULT
    try:
        ttl = float(raw)
    except ValueError:
        return DESKTOP_CACHE_TTL_DEFAULT
    return ttl if math.isfinite(ttl) and ttl >= 0 else DESKTOP_CACHE_TTL_DEFAULT


def _desktop_branch_cap():
    raw = os.environ.get("DESKTOP_BRANCH_MAX_NODES", "")
    try:
        cap = int(raw, 10) if raw else DESKTOP_BRANCH_MAX_NODES
    except ValueError:
        return DESKTOP_BRANCH_MAX_NODES
    return cap if 50 <= cap <= 20000 else DESKTOP_BRANCH_MAX_NODES



def _desktop_cache_path(cache_path=None):
    if cache_path:
        return cache_path
    env_path = os.environ.get("DESKTOP_CACHE_PATH", "")
    if env_path:
        return env_path
    return os.path.join(tempfile.gettempdir(),
                        "desktop-branch-cache.json")


class _DesktopBranchCache:
    def __init__(self, cache_path=None, bypass=False):
        self.path = _desktop_cache_path(cache_path)
        self.ttl = _desktop_cache_ttl()
        self.bypass = bypass
        self.entries = {}
        self.dirty = False
        if self.ttl > 0:
            self._load()

    def _load(self):
        try:
            if os.path.getsize(self.path) <= DESKTOP_CACHE_MAX_BYTES:
                with open(self.path, encoding="utf-8") as handle:
                    stored = json.load(handle)
                branches = stored.get("branches") \
                    if isinstance(stored, dict) else None
                if isinstance(branches, dict):
                    self.entries = {
                        key: entry for key, entry in branches.items()
                        if isinstance(entry, dict)
                        and isinstance(entry.get("tree"), dict)}
        except (OSError, ValueError):
            self.entries = {}
        for (path, key), entry in _DESKTOP_BRANCH_CACHE.items():
            if path == self.path:
                self.entries[key] = entry

    def get(self, key, signature, min_depth=0):
        if self.ttl <= 0 or self.bypass:
            return None
        entry = self.entries.get(key)
        if not entry or entry.get("signature") != signature:
            return None
        if int(entry.get("maxDepth") or DESKTOP_MAX_DEPTH) < min_depth:
            return None
        if time.time() - float(entry.get("collectedAt") or 0) > self.ttl:
            return None
        return entry

    def put(self, key, signature, collected, max_depth=DESKTOP_MAX_DEPTH):
        if self.ttl <= 0:
            return
        entry = {"signature": signature, "collectedAt": time.time(),
                 "nodes": int(collected.get("nodes") or 0),
                 "dead": int(collected.get("dead") or 0),
                 "truncated": bool(collected.get("truncated")),
                 "maxDepth": int(max_depth),
                 "tree": collected["tree"]}
        self.entries[key] = entry
        _DESKTOP_BRANCH_CACHE[(self.path, key)] = entry
        self.dirty = True

    def invalidate(self, key):
        if not key:
            return
        self.entries.pop(key, None)
        _DESKTOP_BRANCH_CACHE.pop((self.path, key), None)
        self.dirty = True

    def save(self):
        if self.ttl <= 0 or not self.dirty:
            return
        now = time.time()
        fresh = {key: entry for key, entry in self.entries.items()
                 if now - float(entry.get("collectedAt") or 0) <= self.ttl}
        payload = json.dumps({"version": 1, "branches": fresh},
                             ensure_ascii=False)
        if len(payload.encode("utf-8", "replace")) > DESKTOP_CACHE_MAX_BYTES:
            return
        tmp_path = f"{self.path}.{os.getpid()}.tmp"
        try:
            with open(tmp_path, "w", encoding="utf-8") as handle:
                handle.write(payload)
            os.replace(tmp_path, self.path)
        except OSError:
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


def _window_signature(window):
    material = [window.get("runtimeId") or "", window.get("name") or "",
                window.get("class") or "", window.get("role") or "",
                window.get("rect") or [], bool(window.get("enabled")),
                bool(window.get("offscreen"))]
    return hashlib.sha256(
        json.dumps(material, ensure_ascii=False).encode("utf-8")).hexdigest()


def _window_key(window, index):
    runtime_id = str(window.get("runtimeId") or "")
    if runtime_id:
        return f"rid:{runtime_id}"
    return f"path:{index}:{window.get('name') or ''}:{window.get('class') or ''}"


def _rebase_branch(tree, index):
    rebased = copy.deepcopy(tree)

    def rewrite(node):
        path = str(node.get("path") or "")
        rest = path.split("/", 1)[1] if "/" in path else ""
        node["path"] = f"{index}/{rest}" if rest else str(index)
        for child in _as_list(node.get("children")):
            if isinstance(child, dict):
                rewrite(child)

    rewrite(rebased)
    return rebased


def _window_matches_hint(window, hint):
    expected, op = hint
    name = str(window.get("name") or "")
    if op == "=":
        return name == expected
    return expected.lower() in name.lower()


def _window_raw_index(window, fallback):
    index = window.get("index") if isinstance(window, dict) else None
    if isinstance(index, int) and not isinstance(index, bool) and index >= 0:
        return index
    return fallback


def _collect_desktop_scoped(runner, catalog, shadow, phases, label, plan,
                            cache):
    listed = runner("windows", "")
    if not isinstance(listed, dict) \
            or not isinstance(listed.get("windows"), list):
        return "fallback", shadow, None, {}
    windows = [window for window in listed["windows"]
               if isinstance(window, dict)]
    raw_indexes = [_window_raw_index(window, position)
                   for position, window in enumerate(windows)]
    hint = plan.get("windowHint")
    hinted = {raw_indexes[position]
              for position, window in enumerate(windows)
              if hint and _window_matches_hint(window, hint)}
    scoped = bool(hinted) and not plan.get("escapesBranch")
    element_hints = [str(item).lower()
                     for item in plan.get("elementHints") or [] if item]

    def relevance(position):
        window = windows[position]
        name = str(window.get("name") or "").lower()
        if raw_indexes[position] in hinted:
            return 0
        if any(item in name or name and name in item
               for item in element_hints):
            return 1
        return 2

    order = sorted(range(len(windows)),
                   key=lambda i: (relevance(i), raw_indexes[i]))
    branch_cap = _desktop_branch_cap()
    scoped_cap = max(branch_cap,
                     DESKTOP_MAX_NODES // max(1, len(hinted))) \
        if scoped else branch_cap
    max_depth = DESKTOP_SCOPED_MAX_DEPTH if scoped else DESKTOP_MAX_DEPTH

    def branch_limits(index):
        if scoped and index in hinted:
            return scoped_cap, DESKTOP_SCOPED_MAX_DEPTH
        return branch_cap, DESKTOP_MAX_DEPTH
    branches = {}
    branch_keys = {}
    dead_total = int(listed.get("dead") or 0)
    collected_count = 0
    cached_count = 0
    stubbed_count = 0
    error_count = 0
    needed = []
    for position in order:
        window = windows[position]
        index = raw_indexes[position]
        key = _window_key(window, index)
        branch_keys[str(index)] = key
        stub = {field: window.get(field) for field in
                ("role", "name", "class", "rect", "enabled", "offscreen",
                 "runtimeId")}
        stub["path"] = str(index)
        stub["children"] = []
        if scoped and index not in hinted:
            branches[index] = {"tree": stub, "nodes": 1, "dead": 0,
                               "truncated": True, "cached": False,
                               "collected": False}
            stubbed_count += 1
            continue
        signature = _window_signature(window)
        cap, depth = branch_limits(index)
        entry = cache.get(key, signature, min_depth=depth)
        if entry is not None:
            branches[index] = {
                "tree": _rebase_branch(entry["tree"], index),
                "nodes": int(entry.get("nodes") or 0),
                "dead": int(entry.get("dead") or 0),
                "truncated": bool(entry.get("truncated")),
                "maxDepth": int(entry.get("maxDepth")
                                or DESKTOP_MAX_DEPTH),
                "cached": True, "collected": False}
            cached_count += 1
            continue
        needed.append((index, window, key, signature, stub, cap, depth))
    results = {}
    if needed:
        request = json.dumps({
            "branchCap": branch_cap, "budget": DESKTOP_MAX_NODES,
            "requests": [
                {"index": index, "maxNodes": cap, "maxDepth": depth,
                 "runtimeId": str(window.get("runtimeId") or "")}
                for index, window, _, _, _, cap, depth in needed]})
        batch = runner("branches", request)
        if isinstance(batch, dict) \
                and isinstance(batch.get("branches"), list):
            for item in batch["branches"]:
                if isinstance(item, dict) \
                        and isinstance(item.get("index"), int):
                    results[item["index"]] = item
        else:
            budget = DESKTOP_MAX_NODES
            for index, window, _, _, _, cap, depth in needed:
                if budget <= 0:
                    results[index] = {"index": index, "skipped": True,
                                      "truncated": True, "nodes": 0,
                                      "dead": 0}
                    continue
                single = runner("branch", json.dumps({
                    "index": index,
                    "runtimeId": str(window.get("runtimeId") or ""),
                    "maxNodes": min(cap, budget), "maxDepth": depth}))
                results[index] = single if isinstance(single, dict) else {}
                budget -= max(int(results[index].get("nodes") or 0), 1)
    for index, _window, key, signature, stub, _cap, depth in needed:
        collected = results.get(index) or {}
        if collected.get("skipped"):
            branches[index] = {"tree": stub, "nodes": 1, "dead": 0,
                               "truncated": True, "cached": False,
                               "collected": False}
            stubbed_count += 1
            continue
        if not collected.get("tree"):
            branches[index] = {"tree": stub, "nodes": 1,
                               "dead": int(collected.get("dead") or 0),
                               "truncated": True, "cached": False,
                               "collected": False,
                               "error": _cap_str(
                                   collected.get(
                                       "error", "branch collection failed"),
                                   200)}
            stubbed_count += 1
            error_count += 1
            continue
        cache.put(key, signature, collected, max_depth=depth)
        nodes = int(collected.get("nodes") or 0)
        dead_total += int(collected.get("dead") or 0)
        branches[index] = {
            "tree": _rebase_branch(collected["tree"], index),
            "nodes": nodes, "dead": int(collected.get("dead") or 0),
            "truncated": bool(collected.get("truncated")),
            "maxDepth": depth,
            "cached": False, "collected": True}
        collected_count += 1
    cache.save()
    if windows and error_count and not collected_count and not cached_count:
        error = next((branches[raw_indexes[position]]["error"]
                      for position in order
                      if branches[raw_indexes[position]].get("error")),
                     "branch collection failed")
        phases.record("Collection", False, f"{label}: {error}")
        return "error", None, None, {"error": error}
    raw_root = {"role": "element", "name": "Desktop", "class": "",
                "rect": [0, 0, 0, 0], "enabled": True, "offscreen": False,
                "path": "", "runtimeId": "",
                "children": [branches[raw_indexes[position]]["tree"]
                             for position in range(len(windows))]}
    stats = {"nodes": 0}
    root = _normalize_desktop_node(raw_root, stats)
    truncated = any(branch["truncated"] for branch in branches.values())
    phases.record(
        "Collection", True,
        f"{label}: {len(windows)} window(s), {collected_count} branch(es) "
        f"collected, {cached_count} cached, {stubbed_count} stubbed"
        + ("; scoped to hinted window(s)" if scoped else ""),
        windows=len(windows), collectedBranches=collected_count,
        cachedBranches=cached_count, stubbedBranches=stubbed_count,
        scoped=scoped, truncated=truncated, dead=dead_total)
    if shadow is None:
        shadow = catalog.ShadowTree(root)
    else:
        shadow.update(root)
    phases.record(
        "Processing", True,
        f"{label}: normalized {stats['nodes']} nodes into shadow tree "
        f"v{shadow.version}",
        nodes=stats["nodes"], shadowVersion=shadow.version,
        truncated=truncated)
    info = {"nodes": stats["nodes"], "dead": dead_total,
            "truncated": truncated, "scoped": scoped,
            "branchCap": scoped_cap, "maxDepth": max_depth,
            "cacheTtl": cache.ttl,
            "collectedBranches": collected_count,
            "cachedBranches": cached_count,
            "stubbedBranches": stubbed_count,
            "branchKeys": branch_keys,
            "branches": [
                {"path": str(raw_indexes[position]),
                 "name": _cap_str(windows[position].get("name") or "", 200),
                 "nodes": branches[raw_indexes[position]]["nodes"],
                 "dead": branches[raw_indexes[position]]["dead"],
                 "truncated": branches[raw_indexes[position]]["truncated"],
                 "maxDepth": branches[raw_indexes[position]].get(
                     "maxDepth", 0),
                 "cached": branches[raw_indexes[position]]["cached"],
                 "collected": branches[raw_indexes[position]]["collected"],
                 **({"error": branches[raw_indexes[position]]["error"]}
                    if branches[raw_indexes[position]].get("error")
                    else {})}
                for position in range(len(windows))]}
    return "ok", shadow, root, info


def _shadow_stats(shadow, info):
    if shadow is None:
        return {"nodes": 0, "hits": 0, "misses": 0, "version": 0}
    stats = {"nodes": info.get("nodes", 0), "dead": info.get("dead", 0),
             "truncated": info.get("truncated", False),
             "hits": shadow.hits, "misses": shadow.misses,
             "version": shadow.version}
    for key in ("scoped", "branchCap", "maxDepth", "cacheTtl",
                "collectedBranches",
                "cachedBranches", "stubbedBranches", "branches"):
        if key in info:
            stats[key] = info[key]
    return stats


def desktop(mode, text="", runner=None, cache_path=None, value=None,
            fresh=False):
    runner = runner or _run_desktop_ps
    phases = PhaseLog()
    if mode == "list":
        phases.record("Planning", True, "list top-level windows")
        result = runner("list", "")
        ok = isinstance(result, dict) and "windows" in result
        phases.record("Collection", ok,
                      f"{len(_as_list(result.get('windows')))} windows"
                      if ok else str(result.get("error", "collection failed")))
        if ok:
            phases.record("Processing", True, "window list as collected")
            phases.record("Analysis", True, "no selection requested")
            phases.record("Dissemination", True, "legacy windows payload")
        else:
            phases.skip_remaining("Collection", "collection failed")
        payload = dict(result) if isinstance(result, dict) else {"ok": False}
        payload["phases"] = phases.as_list()
        return payload
    try:
        catalog = _catalog_module()
    except ImportError as exc:
        if mode == "set":
            phases.record("Planning", False,
                          f"catalog unavailable ({exc}); cannot set value")
            phases.skip_remaining("Planning", "planning check failed")
            return {"ok": False, "set": None,
                    "error": "element catalog unavailable",
                    "phases": phases.as_list()}
        phases.record("Planning", True,
                      f"catalog unavailable ({exc}); legacy name search",
                      degraded=True)
        result = runner(mode, text)
        phases.record("Collection", isinstance(result, dict),
                      "legacy desktop search")
        phases.record("Processing", True, "no shadow tree", degraded=True)
        phases.record("Analysis", True, "first exact or substring match")
        phases.record("Dissemination", True, "legacy payload")
        payload = dict(result) if isinstance(result, dict) else {"ok": False}
        payload["phases"] = phases.as_list()
        payload["degraded"] = True
        return payload
    try:
        plan = _desktop_plan(text, catalog)
    except ValueError as exc:
        phases.record("Planning", False, f"invalid selector: {exc}")
        phases.skip_remaining("Planning", "planning check failed")
        payload = {"ok": False, "error": _cap_str(exc, 500),
                   "phases": phases.as_list()}
        if mode == "find":
            payload["found"] = []
        return payload
    phases.record(
        "Planning", True,
        f"{plan['mode']} plan via axes {','.join(plan['axes'])}",
        mode=plan["mode"], selector=plan["selector"])
    attempts = DESKTOP_ACT_MAX_ATTEMPTS if mode in ("act", "set") else 1
    shadow = None
    info = {}
    last_error = ""
    cache = _DesktopBranchCache(cache_path, bypass=fresh)
    deep = bool(plan.get("windowHint")) and not plan.get("escapesBranch")

    def collect(current_shadow, label):
        status, next_shadow, root, next_info = _collect_desktop_scoped(
            runner, catalog, current_shadow, phases, label, plan, cache)
        if status == "fallback":
            return _collect_desktop_shadow(
                runner, catalog, current_shadow, phases, label,
                max_depth=DESKTOP_SCOPED_MAX_DEPTH if deep
                else DESKTOP_MAX_DEPTH)
        return next_shadow, root, next_info

    def invalidate_branch(target, current_info):
        path = str((target or {}).get("path") or "")
        index = path.split("/", 1)[0] if path else ""
        key = (current_info.get("branchKeys") or {}).get(index)
        if key:
            cache.invalidate(key)
            cache.save()

    for attempt in range(1, attempts + 1):
        label = f"attempt {attempt}/{attempts}"
        shadow, root, info = collect(shadow, label)
        if shadow is None:
            last_error = info.get("error", "collection failed")
            if attempt < attempts:
                continue
            phases.skip_remaining("Collection", last_error)
            payload = {"ok": False, "error": last_error,
                       "attempts": attempt, "phases": phases.as_list()}
            if mode == "find":
                payload["found"] = []
            return payload
        try:
            matches = _desktop_matches(shadow, root, plan, text)
        except ValueError as exc:
            phases.record("Analysis", False, f"{label}: {exc}")
            phases.skip_remaining("Analysis", "analysis check failed")
            return {"ok": False, "error": _cap_str(exc, 500),
                    "found": [] if mode == "find" else None,
                    "phases": phases.as_list()}
        if mode in ("act", "set"):
            matches = sorted(
                matches,
                key=lambda node: (not node.get("enabled"),
                                  bool(node.get("offscreen"))))
        ambiguous = len(matches) > 1
        phases.record(
            "Analysis", True,
            f"{label}: {len(matches)} match(es)"
            + ("; ambiguous, first actionable wins" if ambiguous else ""),
            matches=len(matches), ambiguous=ambiguous)
        if mode == "find":
            found = [_public_desktop_node(node)
                     for node in matches[:DESKTOP_MAX_FOUND]]
            phases.record("Dissemination", True,
                          f"{len(found)} of {len(matches)} match(es) reported")
            return {"ok": True, "found": found, "total": len(matches),
                    "ambiguous": ambiguous, "mode": plan["mode"],
                    "selector": plan["selector"],
                    "shadow": _shadow_stats(shadow, info),
                    "phases": phases.as_list()}
        if not matches:
            phases.record("Dissemination", True, "no match to act on")
            return {"ok": False, "acted": None, "set": None,
                    "remaining": 0,
                    "attempts": attempt, "ambiguous": False,
                    "mode": plan["mode"], "selector": plan["selector"],
                    "shadow": _shadow_stats(shadow, info),
                    "phases": phases.as_list()}
        target = matches[0]
        payload = {"path": target.get("path", ""),
                   "name": target.get("name", ""),
                   "runtimeId": target.get("runtimeId", "")}
        if mode == "set":
            payload["value"] = "" if value is None else str(value)
        request = json.dumps(payload)
        acted_result = runner(
            "set_path" if mode == "set" else "act_path", request)
        if not isinstance(acted_result, dict):
            acted_result = {"ok": False, "error": "act returned no result"}
        if acted_result.get("acted") or acted_result.get("set"):
            remaining = None
            invalidate_branch(target, info)
            shadow, root, info = collect(shadow, "post-act verification")
            if shadow is not None:
                try:
                    remaining = len(_desktop_matches(
                        shadow, root, plan, text))
                except ValueError:
                    remaining = None
            phases.record(
                "Analysis", remaining is not None,
                f"post-act remaining matches: {remaining}",
                remaining=remaining)
            phases.record("Dissemination", True,
                          "acted element and remaining count reported")
            result = {"ok": True, "acted": _public_desktop_node(target),
                      "remaining": remaining, "attempts": attempt,
                      "recovered": attempt > 1, "ambiguous": ambiguous,
                      "pattern": acted_result.get("pattern"),
                      "mode": plan["mode"], "selector": plan["selector"],
                      "shadow": _shadow_stats(shadow, info),
                      "phases": phases.as_list()}
            if mode == "set":
                result["set"] = _public_desktop_node(target)
                result["value"] = acted_result.get("value")
                result["name"] = acted_result.get("name")
                result["verified"] = acted_result.get("verified")
                if acted_result.get("verified") is False:
                    result["ok"] = False
                    result["error"] = "value was not verified"
            return result
        last_error = _cap_str(
            acted_result.get("error")
            or ("element died before act" if acted_result.get("dead")
                else "element changed before act"
                if acted_result.get("stale")
                else "no value pattern" if mode == "set"
                else "no invoke/select/toggle/legacy pattern"),
            500)
        recoverable = bool(acted_result.get("dead")
                           or acted_result.get("stale"))
        if recoverable:
            invalidate_branch(target, info)
        phases.record(
            "Analysis", False,
            f"{label}: act failed ({last_error})"
            + ("; recollecting" if recoverable and attempt < attempts
               else ""),
            recoverable=recoverable)
        if not recoverable or attempt == attempts:
            phases.record("Dissemination", True,
                          "act failure reported with attempt count")
            return {"ok": False, "acted": _public_desktop_node(target),
                    "set": _public_desktop_node(target)
                    if mode == "set" else None,
                    "verified": acted_result.get("verified")
                    if mode == "set" else None,
                    "remaining": None, "attempts": attempt,
                    "recovered": False, "ambiguous": ambiguous,
                    "error": last_error, "mode": plan["mode"],
                    "selector": plan["selector"],
                    "shadow": _shadow_stats(shadow, info),
                    "phases": phases.as_list()}
    phases.record("Dissemination", True, "attempt limit reached")
    return {"ok": False, "error": last_error, "attempts": attempts,
            "phases": phases.as_list()}


JOB_RAW_ROLE = {value: key for key, value in DESKTOP_ROLE_MAP.items()}
