from __future__ import annotations

import base64
import json
import re

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import PhaseLog, _cap_str


SURFACE_RENAME_MAX_ATTEMPTS = 4



SURFACE_PS = r"""
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
Add-Type -AssemblyName System.Windows.Forms
$ErrorActionPreference = 'Stop'
$stepsJson = [Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($args[0]))
$steps = ConvertFrom-Json $stepsJson
$root = [System.Windows.Automation.AutomationElement]::RootElement
$script:Win = $null
$script:Hwnd = 0
$script:OwnedWindow = $false
$script:FolderPath = $null
$script:FolderName = $null
$script:CurrentName = $null
$script:StepAttempts = 1
$script:StepRecoveries = @()
$MaxRenameAttempts = 4
$results = @()
$total = [Diagnostics.Stopwatch]::StartNew()

function FolderPathOf($name) {
  switch ($name) {
    'Downloads' { return (Join-Path $env:USERPROFILE 'Downloads') }
    'Documents' { return [Environment]::GetFolderPath('MyDocuments') }
    'Desktop'   { return [Environment]::GetFolderPath('Desktop') }
    default { throw "folder not allowed: $name" }
  }
}
function ExplorerWindows {
  $found = New-Object System.Collections.ArrayList
  try {
    $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
      [System.Windows.Automation.Condition]::TrueCondition)
    foreach ($w in $wins) {
      try {
        if ($w.Current.ClassName -eq 'CabinetWClass') { [void]$found.Add($w) }
      } catch { }
    }
  } catch { }
  return ,$found
}
function WindowAlive($win) {
  if (-not $win) { return $false }
  try {
    if ($win.Current.ClassName -ne 'CabinetWClass') { return $false }
    if ($script:FolderName -eq 'Downloads' -and $win.Current.Name -and
        -not $win.Current.Name.Contains('Downloads')) { return $false }
    return $true
  } catch { return $false }
}
function FindItem($name) {
  if (-not (WindowAlive $script:Win)) { return $null }
  $base = [IO.Path]::GetFileNameWithoutExtension($name)
  try {
    $all = $script:Win.FindAll([System.Windows.Automation.TreeScope]::Descendants,
      [System.Windows.Automation.Condition]::TrueCondition)
  } catch { return $null }
  foreach ($el in $all) {
    try {
      if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::ListItem -and
          ($el.Current.Name -eq $name -or $el.Current.Name -eq $base)) { return $el }
    } catch { }
  }
  return $null
}
function WaitUntil($block, $timeoutMs) {
  $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
  while ([DateTime]::UtcNow -lt $deadline) {
    try {
      $value = & $block
      if ($value) { return $value }
    } catch { }
    Start-Sleep -Milliseconds 200
  }
  return $null
}
function EscapeSendKeys($text) {
  return ($text -replace '([+^%~(){}[\]])', '{$1}')
}
function FocusWindow {
  try { $script:Win.SetFocus() } catch { return $false }
  Start-Sleep -Milliseconds 400
  return (WindowAlive $script:Win)
}
function ExistingFolderWindow {
  foreach ($w in (ExplorerWindows)) {
    try {
      if ($w.Current.Name -and $script:FolderName -and
          $w.Current.Name.Contains($script:FolderName)) { return $w }
    } catch { }
  }
  return $null
}
function OpenFolderWindow($allowExisting) {
  $win = $null
  $owned = $true
  if ($allowExisting) {
    $win = ExistingFolderWindow
    if ($win) { $owned = $false }
  }
  if (-not $win) {
    $before = @{}
    foreach ($w in (ExplorerWindows)) {
      try { $before[[int]$w.Current.NativeWindowHandle] = $true } catch { }
    }
    try {
      Start-Process explorer.exe -ArgumentList $script:FolderPath
    } catch { return $false }
    $win = WaitUntil {
      foreach ($w in (ExplorerWindows)) {
        try {
          if (-not $before.ContainsKey([int]$w.Current.NativeWindowHandle)) { return $w }
        } catch { }
      }
      return $null
    } 8000
    if (-not $win -and $allowExisting) {
      $win = ExistingFolderWindow
      $owned = $false
    }
  }
  if (-not $win) { return $false }
  $script:Win = $win
  try { $script:Hwnd = [int]$win.Current.NativeWindowHandle } catch { $script:Hwnd = 0 }
  $script:OwnedWindow = $owned
  [void](FocusWindow)
  Start-Sleep -Milliseconds 400
  return (WindowAlive $script:Win)
}
function EnsureWindow {
  try {
    if (WindowAlive $script:Win) {
      if (FocusWindow) { return $true }
    }
    $script:Win = $null
    return (OpenFolderWindow $true)
  } catch { return $false }
}
function RenameAttempt($from, $to, $attempt) {
  if (-not (EnsureWindow)) { throw 'folder window unavailable' }
  $findMs = if ($attempt -eq 1) { 8000 } else { 4000 }
  $item = WaitUntil { FindItem $from } $findMs
  if (-not $item) {
    if (-not (EnsureWindow)) { throw 'folder window died before rename' }
    [System.Windows.Forms.SendKeys]::SendWait('{F5}')
    $item = WaitUntil { FindItem $from } 4000
  }
  if (-not $item) { throw "item not in window: $from" }
  $pattern = $null
  try {
    if ($item.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
      $pattern.Select()
    } else { $item.SetFocus() }
  } catch { throw 'element died while selecting' }
  Start-Sleep -Milliseconds 300
  [System.Windows.Forms.SendKeys]::SendWait('{F2}')
  Start-Sleep -Milliseconds 500
  $toBase = [IO.Path]::GetFileNameWithoutExtension($to)
  $fromBase = [IO.Path]::GetFileNameWithoutExtension($from)
  try {
    $focused = [System.Windows.Automation.AutomationElement]::FocusedElement
    if ($focused) {
      $focusedName = $focused.Current.Name
      $focusedType = $focused.Current.ControlType.ProgrammaticName
      if ($focusedName -and
          -not $focusedName.ToLower().Contains($fromBase.ToLower()) -and
          -not $focusedName.ToLower().Contains($from.ToLower()) -and
          $focusedType -ne 'ControlType.Edit' -and
          $focusedType -ne 'ControlType.Text') {
        throw "focus disputed before typing: $focusedName"
      }
    }
  } catch {
    if ($_.Exception.Message -like 'focus disputed*') { throw }
  }
  [System.Windows.Forms.SendKeys]::SendWait((EscapeSendKeys $toBase))
  Start-Sleep -Milliseconds 200
  [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
  $diskMs = if ($attempt -eq 1) { 8000 } else { 4000 }
  $renamed = WaitUntil {
    (Test-Path (Join-Path $script:FolderPath $to)) -and
    -not (Test-Path (Join-Path $script:FolderPath $from))
  } $diskMs
  if (-not $renamed) { throw "rename not verified on disk: $from -> $to" }
  $itemAfter = WaitUntil { FindItem $to } 5000
  if (-not $itemAfter -and (EnsureWindow)) {
    [System.Windows.Forms.SendKeys]::SendWait('{F5}')
    $itemAfter = WaitUntil { FindItem $to } 4000
  }
  return "renamed $from -> $to verified on disk" +
    $(if ($itemAfter) { ' and in window' } else { ' (window refresh lag)' })
}

foreach ($step in $steps) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $detail = ''
  $ok = $false
  $script:StepAttempts = 1
  $script:StepRecoveries = @()
  try {
    switch ($step.action) {
      'open_folder' {
        $script:FolderName = $step.folder
        $script:FolderPath = FolderPathOf $step.folder
        if (-not (OpenFolderWindow $true)) {
          throw 'explorer window did not appear'
        }
        $detail = "opened $($step.folder) window hwnd=$($script:Hwnd)" +
          $(if ($script:OwnedWindow) { '' } else { ' (adopted existing)' })
        $ok = $true
      }
      'create_text_document' {
        if (-not $script:FolderPath) { throw 'no folder open' }
        $name = $step.name
        $base = [IO.Path]::GetFileNameWithoutExtension($name)
        $candidate = $name
        $n = 2
        while (Test-Path (Join-Path $script:FolderPath $candidate)) {
          $candidate = "$base ($n).txt"
          $n++
        }
        New-Item -ItemType File -Path (Join-Path $script:FolderPath $candidate) | Out-Null
        $onDisk = WaitUntil { Test-Path (Join-Path $script:FolderPath $candidate) } 5000
        if (-not $onDisk) { throw "created file not on disk: $candidate" }
        $item = WaitUntil { FindItem $candidate } 5000
        if (-not $item -and (EnsureWindow)) {
          [System.Windows.Forms.SendKeys]::SendWait('{F5}')
          $item = WaitUntil { FindItem $candidate } 5000
        }
        $detail = "created $candidate verified on disk" + $(if ($item) { ' and in window' } else { ' (window refresh lag)' })
        $script:CurrentName = $candidate
        $ok = $true
      }
      'rename' {
        if (-not $script:FolderPath) { throw 'no folder open' }
        $from = $step.from
        if ($script:CurrentName -and $from -eq 'current') { $from = $script:CurrentName }
        $to = $step.to
        $attempt = 0
        $fatal = $null
        while (-not $ok -and -not $fatal -and $attempt -lt $MaxRenameAttempts) {
          $attempt++
          $script:StepAttempts = $attempt
          $fromOnDisk = Test-Path (Join-Path $script:FolderPath $from)
          $toOnDisk = Test-Path (Join-Path $script:FolderPath $to)
          if ($toOnDisk -and -not $fromOnDisk) {
            $detail = "renamed $from -> $to already verified on disk (attempt $attempt)"
            $ok = $true
            break
          }
          if ($fromOnDisk -and $toOnDisk) {
            $fatal = "target already exists: $to"
            break
          }
          if (-not $fromOnDisk -and -not $toOnDisk) {
            $fatal = "source not on disk: $from"
            break
          }
          try {
            $detail = RenameAttempt $from $to $attempt
            if ($attempt -gt 1) { $detail += " after $attempt attempts" }
            $ok = $true
          } catch {
            $script:StepRecoveries += "attempt ${attempt}: $($_.Exception.Message)"
            if ($attempt -ge $MaxRenameAttempts) {
              $fatal = "rename failed after $MaxRenameAttempts attempts: $($_.Exception.Message)"
              break
            }
            try {
              if (EnsureWindow) {
                [System.Windows.Forms.SendKeys]::SendWait('{ESC}')
              }
            } catch { }
            Start-Sleep -Milliseconds (400 * $attempt)
          }
        }
        if ($ok) {
          $script:CurrentName = $to
        } elseif ($fatal) {
          throw $fatal
        }
      }
      'close_window' {
        if ($script:Win -and $script:OwnedWindow) {
          $hwnd = $script:Hwnd
          try {
            $pattern = $null
            if ($script:Win.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$pattern)) {
              $pattern.Close()
            }
          } catch { }
          $gone = WaitUntil {
            foreach ($w in (ExplorerWindows)) {
              try {
                if ([int]$w.Current.NativeWindowHandle -eq $hwnd) { return $null }
              } catch { }
            }
            return $true
          } 8000
          $detail = "closed own window hwnd=$hwnd" + $(if ($gone) { '' } else { ' (still listed)' })
          $script:Win = $null
          $ok = $true
        } elseif ($script:Win) {
          $detail = 'adopted existing window left open'
          $script:Win = $null
          $ok = $true
        } else {
          $detail = 'no window to close'
          $ok = $true
        }
      }
      default { throw "action not allowed: $($step.action)" }
    }
  } catch {
    $detail = $_.Exception.Message
    $ok = $false
  }
  $sw.Stop()
  $ring = @{ action = $step.action; ok = $ok; ms = [int]$sw.ElapsedMilliseconds;
             detail = $detail; attempts = $script:StepAttempts;
             recoveries = @($script:StepRecoveries);
             current = $script:CurrentName; folder = $script:FolderPath }
  $results += $ring
  Write-Output ("RING " + ($ring | ConvertTo-Json -Depth 5 -Compress))
  [Console]::Out.Flush()
  if (-not $ok) { break }
}
$total.Stop()
$allOk = @($results | Where-Object { -not $_.ok }).Count -eq 0 -and $results.Count -eq $steps.Count
@{ ok = $allOk; total_ms = [int]$total.ElapsedMilliseconds; steps = $results;
   final = $script:CurrentName; folder = $script:FolderPath;
   renameMaxAttempts = $MaxRenameAttempts } |
  ConvertTo-Json -Depth 5 -Compress
"""

SURFACE_ACTIONS = {"open_folder", "create_text_document", "rename",
                   "close_window"}
SURFACE_FOLDERS = {"Downloads", "Documents", "Desktop"}
SURFACE_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._-]*\.txt$")


def _validate_surface_steps(steps):
    if not isinstance(steps, list) or not 1 <= len(steps) <= 50:
        raise ValueError("surface steps must be a list of 1-50")
    folder_open = False
    for step in steps:
        if not isinstance(step, dict):
            raise ValueError("surface step must be an object")
        action = step.get("action")
        if action not in SURFACE_ACTIONS:
            raise ValueError(f"surface action not allowed: {action!r}")
        if action == "open_folder":
            if step.get("folder") not in SURFACE_FOLDERS:
                raise ValueError(
                    f"surface folder not allowed: {step.get('folder')!r}")
            folder_open = True
        if action in ("create_text_document", "rename") and not folder_open:
            raise ValueError(f"surface {action} before open_folder")
        if action == "create_text_document" and not SURFACE_NAME.match(
                str(step.get("name", ""))):
            raise ValueError(f"surface name not allowed: {step.get('name')!r}")
        if action == "rename":
            if step.get("from") != "current" and not SURFACE_NAME.match(
                    str(step.get("from", ""))):
                raise ValueError(f"surface name not allowed: {step.get('from')!r}")
            if not SURFACE_NAME.match(str(step.get("to", ""))):
                raise ValueError(f"surface name not allowed: {step.get('to')!r}")
            if step.get("from") == step.get("to"):
                raise ValueError("surface rename target equals source")
    return steps


def surface_run(steps, runner=None):
    phases = PhaseLog()
    try:
        _validate_surface_steps(steps)
    except ValueError as exc:
        phases.record("Planning", False, str(exc))
        phases.skip_remaining("Planning", "planning check failed")
        return {"ok": False, "error": _cap_str(exc, 500),
                "phases": phases.as_list()}
    renames = sum(1 for step in steps if step.get("action") == "rename")
    phases.record(
        "Planning", True,
        f"{len(steps)} step(s), {renames} rename(s) with up to "
        f"{SURFACE_RENAME_MAX_ATTEMPTS} attempts each",
        steps=len(steps), renames=renames,
        renameMaxAttempts=SURFACE_RENAME_MAX_ATTEMPTS)
    if runner is not None:
        result = runner(steps)
        phases.record("Collection", isinstance(result, dict),
                      "surface result collected")
    else:
        import subprocess
        encoded = base64.b64encode(
            json.dumps(steps).encode("utf-8")).decode("ascii")
        rings = []
        final_line = ""
        try:
            proc = subprocess.Popen(
                ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
                 "-Command", "& {\n" + SURFACE_PS + "\n} " + encoded],
                stdout=subprocess.PIPE, stderr=subprocess.PIPE,
                text=True, encoding="utf-8", errors="replace")
            try:
                for line in proc.stdout:
                    line = line.strip()
                    if line.startswith("RING "):
                        try:
                            rings.append(json.loads(line[5:], strict=False))
                        except ValueError:
                            pass
                    elif line:
                        final_line = line
                proc.wait(timeout=140)
            except subprocess.TimeoutExpired:
                proc.kill()
                phases.record("Collection", False, "surface run timed out")
                phases.skip_remaining("Collection", "collection failed")
                return {"ok": False, "error": "surface run timed out",
                        "rings": rings,
                        "completed_steps": len([r for r in rings if r.get("ok")]),
                        "phases": phases.as_list()}
        except OSError as exc:
            phases.record("Collection", False, str(exc))
            phases.skip_remaining("Collection", "collection failed")
            return {"ok": False, "error": _cap_str(exc, 500),
                    "phases": phases.as_list()}
        if not final_line:
            phases.record("Collection", False, "no output")
            phases.skip_remaining("Collection", "collection failed")
            return {"ok": False, "error": "no output", "rings": rings,
                    "completed_steps": len([r for r in rings if r.get("ok")]),
                    "phases": phases.as_list()}
        try:
            result = json.loads(final_line[final_line.index("{"):], strict=False)
        except ValueError:
            phases.record("Collection", False, "surface output is not JSON")
            phases.skip_remaining("Collection", "collection failed")
            return {"ok": False, "error": _cap_str(final_line, 800),
                    "rings": rings, "phases": phases.as_list()}
        result["rings"] = rings
        result["completed_steps"] = len(
            [r for r in rings if isinstance(r, dict) and r.get("ok")])
        phases.record("Collection", True, "surface result collected")
    if not isinstance(result, dict) \
            or not isinstance(result.get("steps"), list):
        phases.record("Processing", False, "result has no step list")
        phases.skip_remaining("Processing", "processing check failed")
        return {"ok": False, "error": "surface result malformed",
                "phases": phases.as_list()}
    phases.record("Processing", True,
                  f"{len(result['steps'])} step result(s) normalized")
    computed_ok = (
        len(result["steps"]) == len(steps)
        and all(isinstance(step, dict) and step.get("ok")
                for step in result["steps"]))
    consistent = bool(result.get("ok")) == computed_ok
    rename_attempts = sum(
        int(step.get("attempts") or 1) for step in result["steps"]
        if isinstance(step, dict) and step.get("action") == "rename")
    recoveries = sum(
        len(step.get("recoveries") or []) for step in result["steps"]
        if isinstance(step, dict))
    phases.record(
        "Analysis", consistent,
        f"disk/window verification ok={computed_ok}; "
        f"rename attempts={rename_attempts}, recoveries={recoveries}",
        renameAttempts=rename_attempts, recoveries=recoveries,
        consistent=consistent)
    result = dict(result)
    result["ok"] = computed_ok
    phases.record("Dissemination", True,
                  "step results, final name and folder reported")
    result["phases"] = phases.as_list()
    result["renameMaxAttempts"] = SURFACE_RENAME_MAX_ATTEMPTS
    return result
