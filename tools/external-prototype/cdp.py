#!/usr/bin/env python3
from __future__ import annotations
import base64
import binascii
import hashlib
import json
import math
import os
import re
import sys
import time
import urllib.error
import urllib.request

MAX_OUTPUT_BYTES = 262144
MAX_SCREENSHOT_BYTES = 32 * 1024 * 1024
MAX_EXPRESSION_CHARS = 100000
MAX_SELECTOR_CHARS = 10000

USAGE = """usage: cdp.py <command> [args]

commands:
  targets                      list CDP targets (default with no command)
  eval <js>                    evaluate JavaScript, print JSON value
  eval64 <base64-js>           evaluate base64-encoded JavaScript
  click <selector>             el.click() on first match
  mouse_click <selector>       real mouse click at element center
  text <selector>              innerText of first match
  query <selector>             tag/id/class/text/rect/style/attrs of first match
  wait_for <selector> [secs]   poll until match exists (default 10s, 0.1-120)
  resize <width>x<height>      Emulation.setDeviceMetricsOverride (1-16384)
  screenshot <path.png>        Page.captureScreenshot to a PNG file
  hard_reload [selector]       cache-disabled reload, wait for complete
  console                      print window.__eliteConsole buffer
  spy                          map surface elements by catalog role
  find <role> [text]           actionable elements of a role, optional text
  act <role> <text>            click by role+text, verify surface changed
  watch [secs]                 live surface diffs until deadline (default 30)
  catalog                      full element catalog: families, roles, axes
  path <role> <text>           ancestor path of element, root to target
  heal <role> <text>           ranked candidates when exact match fails
  record <secs>                record clicks/keys as event steps (JSON)
  replay64 <base64-json>       replay recorded steps, verify each
  desktop                      native windows via UIA tree (Windows)
  desktop_find <text>          native element by name via UIA
  desktop_act <text>           invoke native element by name, verify
  surface_run <base64-json>    run surface steps, verify each on disk
  heal_image <template.png>    find template image on screen (pure python)
  cursor_on | cursor_off       virtual cursor overlay
  avatar_test | avatar_test2   legacy avatar/menu probes

environment:
  ELITE_CDP_PORT       loopback CDP port, default 9222 (1-65535)
  ELITE_CDP_TIMEOUT    total deadline per CDP call, default 30 (0.1-300)
  ELITE_CDP_URL_MATCH  only pick a page target whose URL contains this
"""

COMMANDS = {
    "targets": (0, 0), "eval": (1, 1), "eval64": (1, 1),
    "click": (1, 1), "mouse_click": (1, 1), "text": (1, 1),
    "query": (1, 1), "wait_for": (1, 2), "resize": (1, 1),
    "screenshot": (1, 1), "hard_reload": (0, 1), "console": (0, 0),
    "cursor_on": (0, 0), "cursor_off": (0, 0),
    "spy": (0, 0), "catalog": (0, 0), "find": (1, 2),
    "act": (2, 2), "watch": (0, 1), "path": (2, 2), "heal": (2, 2),
    "record": (1, 1), "replay64": (1, 1), "desktop": (0, 0),
    "desktop_find": (1, 1), "desktop_act": (1, 1),
    "surface_run": (1, 1),
    "heal_image": (1, 1),
    "avatar_test": (0, 0), "avatar_test2": (0, 0),
}


class CdpError(Exception):

    def __init__(self, kind, message, details=None):
        super().__init__(message)
        self.kind = kind
        self.message = _cap_str(message, 2000)
        self.details = details or {}

    def as_dict(self):
        return {"kind": self.kind, "message": self.message,
                "details": self.details}


def _cap_str(value: object, limit: int) -> str:
    text = value if isinstance(value, str) else str(value)
    return text if len(text) <= limit else text[:limit] + "...[truncated]"


def emit(value: object) -> None:
    text = json.dumps(value, ensure_ascii=False, default=str)
    size = len(text.encode("utf-8", "replace"))
    if size > MAX_OUTPUT_BYTES:
        text = json.dumps({"truncated": True, "bytes": size,
                           "capBytes": MAX_OUTPUT_BYTES,
                           "preview": text[:4000]}, ensure_ascii=False)
    print(text)


def _env_port() -> int:
    raw = os.environ.get("ELITE_CDP_PORT", "9222")
    try:
        port = int(raw, 10)
    except (TypeError, ValueError):
        raise ValueError(f"ELITE_CDP_PORT must be an integer, got {raw!r}")
    if not 1 <= port <= 65535:
        raise ValueError(f"ELITE_CDP_PORT out of range 1-65535: {port}")
    return port


def _env_timeout() -> float:
    raw = os.environ.get("ELITE_CDP_TIMEOUT", "30")
    try:
        timeout = float(raw)
    except (TypeError, ValueError):
        raise ValueError(f"ELITE_CDP_TIMEOUT must be a number, got {raw!r}")
    if not math.isfinite(timeout) or not 0.1 <= timeout <= 300:
        raise ValueError(f"ELITE_CDP_TIMEOUT out of range 0.1-300: {raw!r}")
    return timeout


def _url_match() -> str:
    match = os.environ.get("ELITE_CDP_URL_MATCH", "")
    if len(match) > 500:
        raise ValueError("ELITE_CDP_URL_MATCH longer than 500 chars")
    return match


def _check_text_arg(name: str, value: str, limit: int) -> str:
    if not value or not value.strip():
        raise ValueError(f"{name} must not be empty")
    if len(value) > limit:
        raise ValueError(f"{name} longer than {limit} chars")
    if "\x00" in value:
        raise ValueError(f"{name} must not contain NUL")
    return value


def _validate_screenshot_path(path: str) -> str:
    _check_text_arg("screenshot path", path, 1024)
    if not path.lower().endswith(".png"):
        raise ValueError("screenshot path must end with .png (PNG capture)")
    parent = os.path.dirname(os.path.abspath(path))
    if not os.path.isdir(parent):
        raise ValueError(f"screenshot directory does not exist: {parent}")
    return path


def _validate_args(command: str, args: list) -> dict:
    lo, hi = COMMANDS[command]
    if not lo <= len(args) <= hi:
        want = str(lo) if lo == hi else f"{lo}-{hi}"
        raise ValueError(f"{command} takes {want} argument(s), got {len(args)}")
    parsed = {}
    if command in ("desktop_find", "desktop_act"):
        parsed["text"] = _check_text_arg("text", args[0], 500)
    if command in ("find", "act", "path", "heal"):
        parsed["role"] = _check_text_arg("role", args[0], 100)
        parsed["text"] = (_check_text_arg("text", args[1], 500)
                          if len(args) > 1 else "")
    elif command == "record":
        try:
            seconds = float(args[0])
        except ValueError:
            raise ValueError(f"record seconds must be a number: {args[0]!r}")
        if not math.isfinite(seconds) or not 1 <= seconds <= 600:
            raise ValueError(f"record seconds out of range 1-600: {args[0]!r}")
        parsed["seconds"] = seconds
    elif command == "surface_run":
        _check_text_arg("surface_run argument", args[0],
                        MAX_EXPRESSION_CHARS * 2)
        try:
            parsed["steps"] = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
            raise ValueError(f"surface_run argument is not base64 JSON: {exc}")
        _validate_surface_steps(parsed["steps"])
    elif command == "replay64":
        _check_text_arg("replay64 argument", args[0], MAX_EXPRESSION_CHARS * 2)
        try:
            parsed["steps"] = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
            raise ValueError(f"replay64 argument is not base64 JSON: {exc}")
        if not isinstance(parsed["steps"], list) or len(parsed["steps"]) > 200:
            raise ValueError("replay64 steps must be a list of at most 200")
    elif command == "watch":
        seconds = 30.0
        if args:
            try:
                seconds = float(args[0])
            except ValueError:
                raise ValueError(f"watch seconds must be a number: {args[0]!r}")
            if not math.isfinite(seconds) or not 1 <= seconds <= 600:
                raise ValueError(f"watch seconds out of range 1-600: {args[0]!r}")
        parsed["seconds"] = seconds
    if command in ("click", "mouse_click", "text", "query", "wait_for"):
        parsed["selector"] = _check_text_arg("selector", args[0],
                                             MAX_SELECTOR_CHARS)
    if command == "eval":
        parsed["expression"] = _check_text_arg("expression", args[0],
                                               MAX_EXPRESSION_CHARS)
    elif command == "eval64":
        _check_text_arg("eval64 argument", args[0], MAX_EXPRESSION_CHARS * 2)
        try:
            parsed["expression"] = base64.b64decode(
                args[0], validate=True).decode("utf-8")
        except (binascii.Error, UnicodeDecodeError) as exc:
            raise ValueError(f"eval64 argument is not base64 UTF-8: {exc}")
        _check_text_arg("expression", parsed["expression"],
                        MAX_EXPRESSION_CHARS)
    elif command == "resize":
        match = re.fullmatch(r"(\d{1,5})x(\d{1,5})", args[0])
        if not match:
            raise ValueError(f"resize expects <width>x<height>, got {args[0]!r}")
        width, height = int(match.group(1)), int(match.group(2))
        if not (1 <= width <= 16384 and 1 <= height <= 16384):
            raise ValueError(f"resize out of range 1-16384: {width}x{height}")
        parsed["size"] = (width, height)
    elif command in ("screenshot", "heal_image"):
        parsed["path"] = _validate_screenshot_path(args[0])
    elif command == "wait_for":
        seconds = 10.0
        if len(args) == 2:
            try:
                seconds = float(args[1])
            except ValueError:
                raise ValueError(f"wait_for seconds must be a number: {args[1]!r}")
            if not math.isfinite(seconds) or not 0.1 <= seconds <= 120:
                raise ValueError(f"wait_for seconds out of range 0.1-120: {args[1]!r}")
        parsed["seconds"] = seconds
    elif command == "hard_reload" and args:
        parsed["selector"] = _check_text_arg("selector", args[0],
                                             MAX_SELECTOR_CHARS)
    return parsed


def _write_png(path: str, data_b64: str) -> dict:
    if not isinstance(data_b64, str) or not data_b64:
        raise CdpError("screenshot", "captureScreenshot returned no data")
    if len(data_b64) > MAX_SCREENSHOT_BYTES * 4 // 3 + 4:
        raise CdpError("screenshot", "screenshot payload exceeds size cap")
    try:
        raw = base64.b64decode(data_b64, validate=True)
    except binascii.Error as exc:
        raise CdpError("screenshot", f"screenshot data is not base64: {exc}")
    if not 0 < len(raw) <= MAX_SCREENSHOT_BYTES:
        raise CdpError("screenshot",
                       f"screenshot size out of range: {len(raw)} bytes")
    if not raw.startswith(b"\x89PNG\r\n\x1a\n"):
        raise CdpError("screenshot", "screenshot data is not a PNG")
    tmp = path + ".tmp"
    with open(tmp, "wb") as handle:
        handle.write(raw)
    os.replace(tmp, path)
    return {"saved": path, "bytes": len(raw),
            "sha256": hashlib.sha256(raw).hexdigest()}


def _validate_query_result(value):
    if value is None:
        return None
    if not isinstance(value, dict):
        raise CdpError("query", "query returned a non-object result",
                       {"type": type(value).__name__})
    rect = value.get("rect")
    if (not isinstance(rect, list) or len(rect) != 4
            or not all(isinstance(n, (int, float)) and math.isfinite(n)
                       for n in rect)):
        raise CdpError("query", "query returned an invalid rect",
                       {"rect": _cap_str(rect, 200)})
    attrs = value.get("attrs") if isinstance(value.get("attrs"), dict) else {}
    return {
        "tag": _cap_str(value.get("tag", ""), 64),
        "id": _cap_str(value.get("id", ""), 200),
        "class": _cap_str(value.get("class", ""), 200),
        "text": _cap_str(value.get("text", ""), 500),
        "rect": rect,
        "display": _cap_str(value.get("display", ""), 64),
        "visibility": _cap_str(value.get("visibility", ""), 64),
        "opacity": _cap_str(value.get("opacity", ""), 64),
        "attrs": {_cap_str(k, 100): _cap_str(v, 200)
                  for k, v in list(attrs.items())[:64]},
    }


def _cap_log_value(value):
    if isinstance(value, list):
        return [_cap_str(item, 2000) if isinstance(item, str)
                else _cap_log_value(item) for item in value[:200]]
    if isinstance(value, str):
        return _cap_str(value, 20000)
    if isinstance(value, dict):
        return {_cap_str(k, 100): _cap_log_value(v)
                for k, v in list(value.items())[:100]}
    return value


HTML_ROLES = {
    "a": "link", "button": "button", "form": "form", "img": "picture",
    "li": "listitem", "ol": "list", "option": "listitem",
    "progress": "progressbar", "select": "combobox", "table": "table",
    "tbody": "container", "td": "cell", "textarea": "text",
    "th": "column", "tr": "row", "ul": "list",
}
INPUT_ROLES = {
    "button": "button", "checkbox": "checkbox", "date": "datetime",
    "datetime-local": "datetime", "image": "picture", "month": "datetime",
    "number": "numberpicker", "radio": "radiobutton", "range": "slider",
    "submit": "button", "text": "text", "time": "datetime", "week": "datetime",
}
ARIA_ROLES = {
    "button": "button", "link": "link", "checkbox": "checkbox",
    "radio": "radiobutton", "combobox": "combobox", "listbox": "combobox",
    "menu": "contextmenu", "menubar": "menubar", "menuitem": "menuitem",
    "tab": "tabpage", "tablist": "tabpagelist", "tree": "tree",
    "treeitem": "treeiem", "grid": "table", "row": "row", "cell": "cell",
    "columnheader": "column", "slider": "slider",
    "progressbar": "progressbar", "tooltip": "tooltip", "toolbar": "toolbar",
    "separator": "separator", "scrollbar": "scrollbar", "img": "picture",
    "textbox": "text", "spinbutton": "numberpicker", "switch": "checkbox",
    "dialog": "form", "status": "statusbar", "list": "list",
    "listitem": "listitem",
}
ROLES = [
    "button", "cell", "checkbox", "column", "combobox", "container",
    "contextmenu", "datetime", "desktop", "form", "grip", "host",
    "indicator", "link", "list", "listitem", "menubar", "menuitem",
    "numberpicker", "picture", "progressbar", "radiobutton", "row",
    "scrollbar", "separator", "slider", "statusbar", "table", "tabpage",
    "tabpagelist", "text", "tittlebar", "toolbar", "tooltip", "tree",
    "treeiem", "element",
]

SURFACE_JS = """(() => {
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const counts = {};
  %s.forEach((role) => { counts[role] = 0; });
  const items = [];
  for (const el of document.querySelectorAll("*")) {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    let role = null;
    if (explicit && ariaRoles[explicit]) role = ariaRoles[explicit];
    else if (tag === "input") role = inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    else if (htmlRoles[tag]) role = htmlRoles[tag];
    if (!role || counts[role] === undefined) continue;
    counts[role] += 1;
    if (["button", "link", "checkbox", "radiobutton", "combobox", "text", "menuitem", "tabpage", "slider", "numberpicker", "datetime"].includes(role)) {
      const r = el.getBoundingClientRect();
      items.push({
        role, tag,
        name: (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80),
        id: el.id || "",
        visible: r.width > 0 && r.height > 0,
        disabled: !!el.disabled,
        rect: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)],
      });
    }
  }
  const types = Object.keys(counts).filter((role) => counts[role] > 0);
  return {
    path: location.pathname, title: document.title,
    elements: types.reduce((sum, role) => sum + counts[role], 0),
    elementTypes: types.length,
    counts: Object.fromEntries(types.map((role) => [role, counts[role]])),
    actionable: items.slice(0, 300),
  };
})()""" % (json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES),
           json.dumps(ARIA_ROLES), json.dumps(ROLES))


PATH_JS = """((role, text) => {
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const roleOf = (el) => {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    if (explicit && ariaRoles[explicit]) return ariaRoles[explicit];
    if (tag === "input") return inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    return htmlRoles[tag] || "element";
  };
  const nameOf = (el) => (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80);
  let target = null;
  for (const el of document.querySelectorAll("*")) {
    if (roleOf(el) === role && nameOf(el).toLowerCase().includes(text)) { target = el; break; }
  }
  if (!target) return null;
  const chain = [];
  for (let el = target; el && el !== document.documentElement; el = el.parentElement) {
    chain.unshift({
      role: roleOf(el), tag: (el.tagName || "").toLowerCase(),
      name: nameOf(el).slice(0, 40), id: el.id || "",
    });
  }
  return chain;
})(%s, %s)"""


SYNONYMS = {
    "espiar": ["spy", "inspect", "watch"],
    "spy": ["espiar", "inspect"],
    "evento": ["event", "events"],
    "eventos": ["events", "event"],
    "events": ["eventos", "saved"],
    "salvo": ["saved"],
    "salvos": ["saved"],
    "buscar": ["search", "find"],
    "pesquisar": ["search"],
    "search": ["buscar", "pesquisar"],
    "entrar": ["sign in", "login", "enter"],
    "login": ["sign in", "entrar"],
    "sair": ["sign out", "logout", "exit", "close"],
    "fechar": ["close", "dismiss"],
    "abrir": ["open"],
    "enviar": ["send", "submit"],
    "send": ["enviar"],
    "parar": ["stop", "cancel"],
    "stop": ["parar"],
    "cancelar": ["cancel"],
    "rodar": ["run", "start", "play"],
    "run": ["rodar", "executar"],
    "executar": ["run"],
    "editar": ["edit"],
    "edit": ["editar"],
    "apagar": ["delete", "remove"],
    "delete": ["apagar", "excluir"],
    "excluir": ["delete"],
    "salvar": ["save"],
    "save": ["salvar"],
    "pergunta": ["question", "ask"],
    "ask": ["perguntar", "question"],
    "mensagem": ["message"],
    "message": ["mensagem"],
    "preco": ["price", "pricing"],
    "pricing": ["preco", "preços"],
    "produto": ["product", "products"],
    "products": ["produtos"],
    "recurso": ["resource", "resources"],
    "resources": ["recursos"],
    "solucao": ["solution", "solutions"],
    "solutions": ["soluções"],
    "empresa": ["company", "companies"],
    "companies": ["empresas"],
    "inicio": ["home", "start"],
    "home": ["inicio"],
    "voltar": ["back"],
    "continuar": ["continue", "next"],
    "proximo": ["next"],
    "anterior": ["previous", "back"],
    "confirmar": ["confirm", "ok"],
    "comprar": ["buy", "purchase"],
    "baixar": ["download"],
    "download": ["baixar"],
}

HEAL_JS = """((role, text, synonyms) => {
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const roleOf = (el) => {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    if (explicit && ariaRoles[explicit]) return ariaRoles[explicit];
    if (tag === "input") return inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    return htmlRoles[tag] || "element";
  };
  const nameOf = (el) => (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80);
  const tokens = text.split(/[^a-z0-9]+/).filter(Boolean);
  synonyms = synonyms || [];
  const scored = [];
  for (const el of document.querySelectorAll("*")) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    const name = nameOf(el);
    if (!name) continue;
    const lower = name.toLowerCase();
    let score = 0;
    if (roleOf(el) === role) score += 40;
    if (lower === text) score += 60;
    else if (lower.includes(text)) score += 45;
    else score += tokens.filter((tok) => lower.includes(tok)).length * 15;
    if (synonyms.some((syn) => lower === syn || lower.includes(syn))) score += 50;
    if (score >= 40) scored.push({ role: roleOf(el), name, score,
      rect: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)] });
  }
  return scored.sort((a, b) => b.score - a.score).slice(0, 5);
})(%s, %s, %s)"""

RECORD_JS = """(() => {
  if (window.__eliteRecord) return "already";
  window.__eliteRecord = [];
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const roleOf = (el) => {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    if (explicit && ariaRoles[explicit]) return ariaRoles[explicit];
    if (tag === "input") return inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    return htmlRoles[tag] || "element";
  };
  const nameOf = (el) => (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80);
  window.__eliteRecordClick = (event) => {
    const el = event.target.closest("button, a, input, select, textarea, [role]") || event.target;
    window.__eliteRecord.push({ action: "click", role: roleOf(el), text: nameOf(el) });
  };
  window.__eliteRecordKey = (event) => {
    if (event.key === "Enter" || event.key === "Tab" || event.key === "Escape") {
      window.__eliteRecord.push({ action: "key", key: event.key });
    }
  };
  document.addEventListener("click", window.__eliteRecordClick, true);
  document.addEventListener("keydown", window.__eliteRecordKey, true);
  return "recording";
})()""" % (json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES), json.dumps(ARIA_ROLES))


def heal_candidates(cdp, role, text):
    expanded = []
    for token in re.split(r"[^a-z0-9]+", text.lower()):
        expanded.extend(SYNONYMS.get(token, []))
    expanded.extend(SYNONYMS.get(text.lower(), []))
    return cdp.evaluate(HEAL_JS % (
        json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES),
        json.dumps(ARIA_ROLES), json.dumps(role), json.dumps(text),
        json.dumps(sorted(set(expanded)))))


DESKTOP_PS = r"""
Add-Type -AssemblyName UIAutomationClient
Add-Type -AssemblyName UIAutomationTypes
$root = [System.Windows.Automation.AutomationElement]::RootElement
$walker = [System.Windows.Automation.TreeWalker]::ControlViewWalker
function RoleOf($el) {
  try { return $el.Current.ControlType.ProgrammaticName.Replace('ControlType.','').ToLower() } catch { return 'element' }
}
function Info($el) {
  $r = $el.Current.BoundingRectangle
  return @{ role = (RoleOf $el); name = $el.Current.Name; class = $el.Current.ClassName;
            rect = @([int]$r.X, [int]$r.Y, [int]$r.Width, [int]$r.Height);
            enabled = $el.Current.IsEnabled; offscreen = $el.Current.IsOffscreen }
}
$mode = $args[0]
$text = $args[1]
if ($mode -eq 'list') {
  $windows = @()
  $children = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($child in $children) {
    if ($child.Current.Name) { $windows += (Info $child) }
  }
  @{ windows = $windows } | ConvertTo-Json -Depth 4 -Compress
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
      if ($el.Current.Name -and $el.Current.Name.ToLower().Contains($text.ToLower())) {
        $matches += (Info $el)
        if ($matches.Count -ge 5) { break }
      }
    }
    @{ found = $matches } | ConvertTo-Json -Depth 4 -Compress
  } elseif ($mode -eq 'find') {
    $matches = @()
    foreach ($el in $found) { $matches += (Info $el) }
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
    }
    Start-Sleep -Milliseconds 600
    $still = $root.FindAll([System.Windows.Automation.TreeScope]::Descendants, $cond)
    @{ ok = $acted; acted = $before; remaining = $still.Count } | ConvertTo-Json -Depth 4 -Compress
  }
}
"""


def desktop(mode, text=""):
    import subprocess
    result = subprocess.run(
        ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
         "-Command", "& {\n" + DESKTOP_PS + "\n} " + mode + " "
         + json.dumps(text)],
        capture_output=True, text=True, timeout=60)
    out = result.stdout.strip()
    if not out:
        return {"ok": False, "error": _cap_str(result.stderr, 500)}
    try:
        return json.loads(out)
    except ValueError:
        return {"ok": False, "error": _cap_str(out, 500)}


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
$script:FolderPath = $null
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
  $wins = $root.FindAll([System.Windows.Automation.TreeScope]::Children,
    [System.Windows.Automation.Condition]::TrueCondition)
  $found = @()
  foreach ($w in $wins) {
    if ($w.Current.ClassName -eq 'CabinetWClass') { $found += $w }
  }
  return $found
}
function FindItem($name) {
  if (-not $script:Win) { return $null }
  $base = [IO.Path]::GetFileNameWithoutExtension($name)
  $all = $script:Win.FindAll([System.Windows.Automation.TreeScope]::Descendants,
    [System.Windows.Automation.Condition]::TrueCondition)
  foreach ($el in $all) {
    if ($el.Current.ControlType -eq [System.Windows.Automation.ControlType]::ListItem -and
        ($el.Current.Name -eq $name -or $el.Current.Name -eq $base)) { return $el }
  }
  return $null
}
function WaitUntil($block, $timeoutMs) {
  $deadline = [DateTime]::UtcNow.AddMilliseconds($timeoutMs)
  while ([DateTime]::UtcNow -lt $deadline) {
    $value = & $block
    if ($value) { return $value }
    Start-Sleep -Milliseconds 200
  }
  return $null
}
function EscapeSendKeys($text) {
  return ($text -replace '([+^%~(){}[\]])', '{$1}')
}

foreach ($step in $steps) {
  $sw = [Diagnostics.Stopwatch]::StartNew()
  $detail = ''
  $ok = $false
  try {
    switch ($step.action) {
      'open_folder' {
        $script:FolderPath = FolderPathOf $step.folder
        $before = @{}
        foreach ($w in (ExplorerWindows)) { $before[[int]$w.Current.NativeWindowHandle] = $true }
        Start-Process explorer.exe -ArgumentList $script:FolderPath
        $win = WaitUntil {
          foreach ($w in (ExplorerWindows)) {
            if (-not $before.ContainsKey([int]$w.Current.NativeWindowHandle)) { return $w }
          }
          return $null
        } 10000
        if (-not $win) { throw 'explorer window did not appear' }
        $script:Win = $win
        $script:Hwnd = [int]$win.Current.NativeWindowHandle
        $win.SetFocus()
        Start-Sleep -Milliseconds 600
        $detail = "opened $($step.folder) window hwnd=$($script:Hwnd)"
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
        if (-not $item) {
          $script:Win.SetFocus()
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
        if (-not (Test-Path (Join-Path $script:FolderPath $from))) { throw "source not on disk: $from" }
        if (Test-Path (Join-Path $script:FolderPath $to)) { throw "target already exists: $to" }
        $script:Win.SetFocus()
        Start-Sleep -Milliseconds 300
        $item = WaitUntil { FindItem $from } 8000
        if (-not $item) { throw "item not in window: $from" }
        $pattern = $null
        if ($item.TryGetCurrentPattern([System.Windows.Automation.SelectionItemPattern]::Pattern, [ref]$pattern)) {
          $pattern.Select()
        } else { $item.SetFocus() }
        Start-Sleep -Milliseconds 300
        [System.Windows.Forms.SendKeys]::SendWait('{F2}')
        Start-Sleep -Milliseconds 500
        $toBase = [IO.Path]::GetFileNameWithoutExtension($to)
        [System.Windows.Forms.SendKeys]::SendWait((EscapeSendKeys $toBase))
        Start-Sleep -Milliseconds 200
        [System.Windows.Forms.SendKeys]::SendWait('{ENTER}')
        $renamed = WaitUntil {
          (Test-Path (Join-Path $script:FolderPath $to)) -and
          -not (Test-Path (Join-Path $script:FolderPath $from))
        } 8000
        if (-not $renamed) { throw "rename not verified on disk: $from -> $to" }
        $itemAfter = WaitUntil { FindItem $to } 5000
        $detail = "renamed $from -> $to verified on disk" + $(if ($itemAfter) { ' and in window' } else { ' (window refresh lag)' })
        $script:CurrentName = $to
        $ok = $true
      }
      'close_window' {
        if ($script:Win) {
          $pattern = $null
          if ($script:Win.TryGetCurrentPattern([System.Windows.Automation.WindowPattern]::Pattern, [ref]$pattern)) {
            $pattern.Close()
          }
          $hwnd = $script:Hwnd
          $gone = WaitUntil {
            foreach ($w in (ExplorerWindows)) {
              if ([int]$w.Current.NativeWindowHandle -eq $hwnd) { return $null }
            }
            return $true
          } 8000
          $detail = "closed own window hwnd=$hwnd" + $(if ($gone) { '' } else { ' (still listed)' })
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
  $results += @{ action = $step.action; ok = $ok; ms = [int]$sw.ElapsedMilliseconds; detail = $detail }
  if (-not $ok) { break }
}
$total.Stop()
$allOk = @($results | Where-Object { -not $_.ok }).Count -eq 0 -and $results.Count -eq $steps.Count
@{ ok = $allOk; total_ms = [int]$total.ElapsedMilliseconds; steps = $results;
   final = $script:CurrentName; folder = $script:FolderPath } |
  ConvertTo-Json -Depth 5 -Compress
"""

SURFACE_ACTIONS = {"open_folder", "create_text_document", "rename",
                   "close_window"}
SURFACE_FOLDERS = {"Downloads", "Documents", "Desktop"}
SURFACE_NAME = re.compile(r"^[A-Za-z0-9][A-Za-z0-9 ._-]*\.txt$")


def _validate_surface_steps(steps):
    if not isinstance(steps, list) or not 1 <= len(steps) <= 50:
        raise ValueError("surface steps must be a list of 1-50")
    for step in steps:
        if not isinstance(step, dict):
            raise ValueError("surface step must be an object")
        action = step.get("action")
        if action not in SURFACE_ACTIONS:
            raise ValueError(f"surface action not allowed: {action!r}")
        if action == "open_folder" and step.get("folder") not in SURFACE_FOLDERS:
            raise ValueError(f"surface folder not allowed: {step.get('folder')!r}")
        if action == "create_text_document" and not SURFACE_NAME.match(
                str(step.get("name", ""))):
            raise ValueError(f"surface name not allowed: {step.get('name')!r}")
        if action == "rename":
            if step.get("from") != "current" and not SURFACE_NAME.match(
                    str(step.get("from", ""))):
                raise ValueError(f"surface name not allowed: {step.get('from')!r}")
            if not SURFACE_NAME.match(str(step.get("to", ""))):
                raise ValueError(f"surface name not allowed: {step.get('to')!r}")
    return steps


def surface_run(steps):
    import subprocess
    _validate_surface_steps(steps)
    encoded = base64.b64encode(
        json.dumps(steps).encode("utf-8")).decode("ascii")
    try:
        result = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
             "-Command", "& {\n" + SURFACE_PS + "\n} " + encoded],
            capture_output=True, text=True, timeout=110)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 500)}
    out = result.stdout.strip()
    if not out:
        return {"ok": False, "error": _cap_str(result.stderr, 800)}
    try:
        return json.loads(out.splitlines()[-1])
    except ValueError:
        return {"ok": False, "error": _cap_str(out, 800)}


def _read_png(path):
    import struct as _struct
    import zlib as _zlib
    with open(path, "rb") as handle:
        data = handle.read()
    if not data.startswith(b"\x89PNG\r\n\x1a\n"):
        raise CdpError("heal_image", f"not a PNG: {path}")
    pos = 8
    width = height = bit_depth = color_type = None
    idat = b""
    palette = None
    while pos < len(data):
        length = _struct.unpack(">I", data[pos:pos + 4])[0]
        kind = data[pos + 4:pos + 8]
        chunk = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR":
            width, height, bit_depth, color_type = _struct.unpack(
                ">IIBB", chunk[:10])
        elif kind == b"PLTE":
            palette = chunk
        elif kind == b"IDAT":
            idat += chunk
        elif kind == b"IEND":
            break
        pos += 12 + length
    if bit_depth != 8 or color_type not in (0, 2, 3, 4, 6):
        raise CdpError("heal_image",
                       f"unsupported PNG depth={bit_depth} type={color_type}")
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}[color_type]
    raw = _zlib.decompress(idat)
    stride = width * channels
    pixels = bytearray(width * height)
    prev = bytearray(stride)
    offset = 0
    for y in range(height):
        filt = raw[offset]
        line = bytearray(raw[offset + 1:offset + 1 + stride])
        offset += 1 + stride
        if filt == 1:
            for i in range(channels, stride):
                line[i] = (line[i] + line[i - channels]) & 0xFF
        elif filt == 2:
            for i in range(stride):
                line[i] = (line[i] + prev[i]) & 0xFF
        elif filt == 3:
            for i in range(stride):
                left = line[i - channels] if i >= channels else 0
                line[i] = (line[i] + ((left + prev[i]) >> 1)) & 0xFF
        elif filt == 4:
            for i in range(stride):
                a = line[i - channels] if i >= channels else 0
                b = prev[i]
                c = prev[i - channels] if i >= channels else 0
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                pred = a if (pa <= pb and pa <= pc) else (b if pb <= pc else c)
                line[i] = (line[i] + pred) & 0xFF
        prev = line
        for x in range(width):
            base = x * channels
            if color_type == 0:
                pixels[y * width + x] = line[base]
            elif color_type == 3:
                idx = line[base] * 3
                if palette and idx + 2 < len(palette):
                    pixels[y * width + x] = (
                        palette[idx] * 299 + palette[idx + 1] * 587
                        + palette[idx + 2] * 114) // 1000
            else:
                pixels[y * width + x] = (
                    line[base] * 299 + line[base + 1] * 587
                    + line[base + 2] * 114) // 1000
    return width, height, pixels


def heal_image(template_path):
    import subprocess
    import tempfile
    tw, th, template = _read_png(template_path)
    shot = os.path.join(tempfile.gettempdir(), "elite-heal-screen.png")
    ps = (
        "Add-Type -AssemblyName System.Windows.Forms,System.Drawing; "
        "$b=[System.Windows.Forms.Screen]::PrimaryScreen.Bounds; "
        "$bmp=New-Object System.Drawing.Bitmap $b.Width,$b.Height; "
        "$g=[System.Drawing.Graphics]::FromImage($bmp); "
        "$g.CopyFromScreen($b.Location,[System.Drawing.Point]::Empty,$b.Size); "
        f"$bmp.Save('{shot}',[System.Drawing.Imaging.ImageFormat]::Png); "
        "$b.Width.ToString()+'x'+$b.Height.ToString()")
    result = subprocess.run(
        ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
         "-Command", ps], capture_output=True, text=True, timeout=60)
    if result.returncode != 0 or not os.path.exists(shot):
        return {"ok": False, "error": _cap_str(result.stderr, 500)}
    sw, sh, screen = _read_png(shot)
    step = 2
    best = None
    for y in range(0, sh - th, step):
        for x in range(0, sw - tw, step):
            diff = 0
            count = 0
            for ty in range(0, th, 2):
                srow = (y + ty) * sw + x
                trow = ty * tw
                for tx in range(0, tw, 2):
                    diff += abs(screen[srow + tx] - template[trow + tx])
                    count += 1
            score = 1.0 - (diff / max(count, 1)) / 255.0
            if best is None or score > best[0]:
                best = (score, x, y)
    score, x, y = best
    return {"ok": score >= 0.9, "score": round(score, 4),
            "rect": [x, y, tw, th],
            "center": [x + tw // 2, y + th // 2],
            "screen": [sw, sh]}


def surface(cdp):
    return cdp.evaluate(SURFACE_JS)


def targets(port: int, timeout: float) -> list:
    with urllib.request.urlopen(f"http://127.0.0.1:{port}/json",
                                timeout=min(10.0, timeout)) as response:
        try:
            data = json.load(response)
        except ValueError as exc:
            raise CdpError("targets", f"/json is not valid JSON: {exc}")
    if not isinstance(data, list):
        raise CdpError("targets", "/json did not return a list")
    return [t for t in data if isinstance(t, dict)]


def page_ws(port: int, timeout: float, url_match: str) -> str:
    for target in targets(port, timeout):
        if (target.get("type") == "page" and target.get("webSocketDebuggerUrl")
                and (not url_match or url_match in str(target.get("url", "")))):
            return target["webSocketDebuggerUrl"]
    raise CdpError("targets",
                   f"no page target matching {url_match!r}" if url_match
                   else "no page target")


class Cdp:
    def __init__(self, port, timeout, url_match):
        try:
            import websocket
        except ImportError as exc:
            raise CdpError("dependency", f"websocket-client missing: {exc}")
        self._timeout_exc = getattr(websocket, "WebSocketTimeoutException",
                                    TimeoutError)
        self.timeout = timeout
        try:
            self.ws = websocket.create_connection(
                page_ws(port, timeout, url_match), timeout=timeout)
        except CdpError:
            raise
        except Exception as exc:
            raise CdpError("connect", _cap_str(exc, 500), {"port": port})
        self.next_id = 0

    def close(self):
        try:
            self.ws.close()
        except Exception:
            pass

    def call(self, method, params=None, timeout=None):
        budget = self.timeout if timeout is None else timeout
        if not math.isfinite(budget) or budget <= 0:
            raise CdpError("timeout", f"invalid deadline budget: {budget!r}",
                           {"method": method})
        deadline = time.monotonic() + budget
        self.next_id += 1
        mid = self.next_id
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            raise CdpError("timeout", f"{method} deadline exceeded before send",
                           {"method": method, "timeoutSeconds": budget})
        self.ws.settimeout(remaining)
        self.ws.send(json.dumps({"id": mid, "method": method,
                                 "params": params or {}}))
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                raise CdpError("timeout",
                               f"{method} exceeded total deadline {budget}s",
                               {"method": method, "timeoutSeconds": budget})
            self.ws.settimeout(remaining)
            try:
                raw = self.ws.recv()
            except (self._timeout_exc, TimeoutError, OSError) as exc:
                if time.monotonic() >= deadline:
                    raise CdpError(
                        "timeout",
                        f"{method} exceeded total deadline {budget}s",
                        {"method": method, "timeoutSeconds": budget}) from exc
                raise
            try:
                message = json.loads(raw)
            except (ValueError, TypeError) as exc:
                raise CdpError("protocol", f"non-JSON CDP message: {exc}",
                               {"method": method})
            if not isinstance(message, dict) or message.get("id") != mid:
                continue
            if isinstance(message.get("error"), dict):
                error = message["error"]
                raise CdpError("protocol",
                               _cap_str(error.get("message", "CDP error"), 500),
                               {"method": method, "code": error.get("code"),
                                "data": _cap_str(error.get("data", ""), 500)})
            return message

    def evaluate(self, expression, timeout=None):
        result = self.call("Runtime.evaluate", {
            "expression": expression, "returnByValue": True,
            "awaitPromise": True}, timeout=timeout)
        payload = result.get("result") or {}
        details = payload.get("exceptionDetails")
        if details:
            exception = details.get("exception") or {}
            description = (exception.get("description")
                           or exception.get("value")
                           or details.get("text") or "evaluation failed")
            raise CdpError("evaluate", _cap_str(description, 2000), {
                "text": _cap_str(details.get("text", ""), 500),
                "lineNumber": details.get("lineNumber"),
                "columnNumber": details.get("columnNumber"),
                "url": _cap_str(details.get("url", ""), 500),
                "exceptionClass": _cap_str(exception.get("className", ""), 200),
                "exceptionValue": _cap_str(exception.get("value", ""), 500),
            })
        return (payload.get("result") or {}).get("value")


def main(argv: list | None = None) -> int:
    argv = list(sys.argv[1:] if argv is None else argv)
    if argv and argv[0] in ("-h", "--help", "help"):
        print(USAGE, end="")
        return 0
    command = argv[0] if argv else "targets"
    args = argv[1:]
    try:
        if command not in COMMANDS:
            raise ValueError(f"unknown command: {command!r}")
        parsed = _validate_args(command, args)
        port = _env_port()
        timeout = _env_timeout()
        url_match = _url_match()
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        print(USAGE, end="", file=sys.stderr)
        return 2
    cdp = None
    try:
        if command == "targets":
            emit(targets(port, timeout))
            return 0
        if command in ("catalog", "desktop", "desktop_find",
                       "desktop_act", "heal_image", "surface_run"):
            return _dispatch(None, command, parsed, timeout)
        cdp = Cdp(port, timeout, url_match)
        return _dispatch(cdp, command, parsed, timeout)
    except CdpError as exc:
        emit({"ok": False, "error": exc.as_dict()})
        return 1
    except (OSError, urllib.error.URLError) as exc:
        emit({"ok": False, "error": {"kind": "connect",
                                     "message": _cap_str(exc, 500),
                                     "details": {"port": port}}})
        return 1
    finally:
        if cdp is not None:
            cdp.close()


def _dispatch(cdp, command, parsed, timeout):
    if command in ("eval", "eval64"):
        emit(cdp.evaluate(parsed["expression"]))
    elif command == "click":
        selector = json.dumps(parsed["selector"])
        emit(cdp.evaluate(
            f"(()=>{{const el=document.querySelector({selector});"
            f"if(!el)return 'not found';el.click();return 'clicked'}})()"))
    elif command == "text":
        selector = json.dumps(parsed["selector"])
        emit(cdp.evaluate(
            f"(()=>{{const el=document.querySelector({selector});"
            f"return el?el.innerText:null}})()"))
    elif command == "resize":
        width, height = parsed["size"]
        emit(cdp.call("Emulation.setDeviceMetricsOverride", {
            "width": width, "height": height,
            "deviceScaleFactor": 1, "mobile": False}))
    elif command == "screenshot":
        result = cdp.call("Page.captureScreenshot", {"format": "png"})
        emit(_write_png(parsed["path"],
                        (result.get("result") or {}).get("data")))
    elif command == "query":
        selector = json.dumps(parsed["selector"])
        emit(_validate_query_result(cdp.evaluate(
            f"(()=>{{const e=document.querySelector({selector});if(!e)return null;"
            "const r=e.getBoundingClientRect();const s=getComputedStyle(e);"
            "return {tag:e.tagName,id:e.id,class:e.className.toString().slice(0,120),"
            "text:e.innerText?e.innerText.slice(0,200):'',"
            "rect:[r.x,r.y,r.width,r.height],display:s.display,"
            "visibility:s.visibility,opacity:s.opacity,"
            "attrs:Object.fromEntries([...e.attributes].map(a=>[a.name,a.value.slice(0,120)]))}})()")))
    elif command == "mouse_click":
        selector = json.dumps(parsed["selector"])
        center = cdp.evaluate(
            f"(()=>{{const e=document.querySelector({selector});if(!e)return null;"
            "const r=e.getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
        if not (isinstance(center, list) and len(center) == 2
                and all(isinstance(n, (int, float)) and math.isfinite(n)
                        for n in center)):
            emit({"error": "not found"})
        else:
            for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
                cdp.call("Input.dispatchMouseEvent", {
                    "type": event_type, "x": center[0], "y": center[1],
                    "button": "left", "clickCount": 1})
            emit({"clicked": center})
    elif command == "wait_for":
        selector = json.dumps(parsed["selector"])
        deadline = time.monotonic() + parsed["seconds"]
        found = False
        while True:
            remaining = deadline - time.monotonic()
            if remaining <= 0:
                break
            found = bool(cdp.evaluate(
                f"!!document.querySelector({selector})",
                timeout=min(remaining, timeout)))
            if found:
                break
            remaining = deadline - time.monotonic()
            if remaining > 0:
                time.sleep(min(0.25, remaining))
        emit({"found": found})
    elif command == "hard_reload":
        selector = parsed.get("selector")

        def snapshot(budget=None):
            return cdp.evaluate(
                "(()=>({href:location.href,title:document.title,"
                "readyState:document.readyState,"
                "phxConnected:!!document.querySelector('.phx-connected'),"
                "resources:performance.getEntriesByType('resource')"
                ".map(r=>r.name).filter(u=>/\\.(css|js)(\\?|$)/.test(u))}))()",
                timeout=budget)

        before = snapshot()
        for method, params in (
            ("Network.enable", {}),
            ("Network.setCacheDisabled", {"cacheDisabled": True}),
            ("Network.clearBrowserCache", {}),
            ("Page.enable", {}),
            ("Page.reload", {"ignoreCache": True}),
        ):
            try:
                cdp.call(method, params)
            except CdpError as exc:
                emit({"ok": False, "stage": method,
                      "error": exc.as_dict(), "before": before})
                return 1
        deadline = time.monotonic() + 20
        after = None
        selector_found = None
        while time.monotonic() < deadline:
            remaining = deadline - time.monotonic()
            try:
                after = snapshot(budget=min(5.0, remaining, timeout))
                if selector:
                    remaining = deadline - time.monotonic()
                    if remaining <= 0:
                        break
                    selector_found = bool(cdp.evaluate(
                        "!!document.querySelector("
                        + json.dumps(selector) + ")",
                        timeout=min(5.0, remaining, timeout)))
            except Exception:
                after = None
            if (after and after.get("readyState") == "complete"
                    and (not (before and before.get("phxConnected"))
                         or after.get("phxConnected"))
                    and (not selector or selector_found)):
                break
            remaining = deadline - time.monotonic()
            if remaining > 0:
                time.sleep(min(0.25, remaining))
        ok = bool(after and after.get("readyState") == "complete"
                  and (not (before and before.get("phxConnected"))
                       or after.get("phxConnected"))
                  and (not selector or selector_found))
        emit({"ok": ok, "selector": selector,
              "selectorFound": selector_found,
              "before": before, "after": after})
        return 0 if ok else 1
    elif command == "spy":
        emit(surface(cdp))
    elif command == "catalog":
        try:
            sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
            import element_catalog
            emit({
                "families": {name: len(values) for name, values
                             in element_catalog.NODE_NAME.items()},
                "nodeName": element_catalog.NODE_NAME,
                "axis": element_catalog.AXIS,
                "aliases": element_catalog.ALIASES,
                "htmlRoles": element_catalog.HTML_ROLE_ALIASES,
                "inputRoles": element_catalog.INPUT_ROLE_ALIASES,
            })
        except ImportError as exc:
            emit({"ok": False, "error": f"element_catalog missing: {exc}"})
    elif command == "find":
        role, text = parsed["role"].lower(), parsed["text"].lower()
        found = [item for item in surface(cdp)["actionable"]
                 if item["role"] == role
                 and (not text or text in item["name"].lower())]
        emit({"role": role, "text": parsed["text"], "found": found})
    elif command == "act":
        role, text = parsed["role"].lower(), parsed["text"].lower()
        before = surface(cdp)
        target = next((item for item in before["actionable"]
                       if item["role"] == role and item["visible"]
                       and not item["disabled"]
                       and text in item["name"].lower()), None)
        if target is None:
            emit({"ok": False, "error": "not found", "role": role,
                  "text": parsed["text"]})
        else:
            x = target["rect"][0] + target["rect"][2] / 2
            y = target["rect"][1] + target["rect"][3] / 2
            for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
                cdp.call("Input.dispatchMouseEvent", {
                    "type": event_type, "x": x, "y": y,
                    "button": "left", "clickCount": 1})
            time.sleep(0.6)
            after = surface(cdp)
            emit({"ok": True, "acted": target,
                  "changed": (before["path"] != after["path"]
                              or before["counts"] != after["counts"]),
                  "before": {"path": before["path"],
                             "elements": before["elements"]},
                  "after": {"path": after["path"],
                            "elements": after["elements"],
                            "counts": after["counts"]}})
    elif command == "watch":
        deadline = time.monotonic() + parsed["seconds"]
        last = surface(cdp)
        emit({"event": "surface", "at": 0, "path": last["path"],
              "elements": last["elements"], "counts": last["counts"]})
        started = time.monotonic()
        while time.monotonic() < deadline:
            time.sleep(0.5)
            try:
                now = surface(cdp)
            except CdpError:
                continue
            if now["path"] != last["path"] or now["counts"] != last["counts"]:
                emit({"event": "diff",
                      "at": round(time.monotonic() - started, 1),
                      "path": now["path"], "elements": now["elements"],
                      "counts": now["counts"]})
                last = now
        emit({"event": "end", "seconds": parsed["seconds"]})
    elif command == "path":
        role, text = parsed["role"].lower(), parsed["text"].lower()
        chain = cdp.evaluate(PATH_JS % (
            json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES),
            json.dumps(ARIA_ROLES), json.dumps(role), json.dumps(text)))
        emit({"role": role, "text": parsed["text"], "path": chain})
    elif command == "heal":
        role, text = parsed["role"].lower(), parsed["text"].lower()
        candidates = heal_candidates(cdp, role, text)
        emit({"role": role, "text": parsed["text"],
              "candidates": candidates})
    elif command == "record":
        emit({"record": cdp.evaluate(RECORD_JS)})
        time.sleep(parsed["seconds"])
        steps = cdp.evaluate(
            "(()=>{const steps=window.__eliteRecord||[];"
            "document.removeEventListener('click',window.__eliteRecordClick,true);"
            "document.removeEventListener('keydown',window.__eliteRecordKey,true);"
            "window.__eliteRecord=null;return steps})()")
        emit({"steps": steps})
    elif command == "replay64":
        results = []
        for step in parsed["steps"]:
            if not isinstance(step, dict):
                results.append({"step": step, "ok": False,
                                "error": "not an object"})
                continue
            if step.get("action") == "key":
                key = str(step.get("key", ""))
                for event_type in ("keyDown", "keyUp"):
                    cdp.call("Input.dispatchKeyEvent", {
                        "type": event_type, "key": key, "code": key})
                results.append({"step": step, "ok": True})
                continue
            role = str(step.get("role", "")).lower()
            text = str(step.get("text", "")).lower()
            before = surface(cdp)
            target = next((item for item in before["actionable"]
                           if item["role"] == role and item["visible"]
                           and not item["disabled"]
                           and text in item["name"].lower()), None)
            if target is None:
                candidates = heal_candidates(cdp, role, text)
                results.append({"step": step, "ok": False,
                                "error": "not found",
                                "candidates": candidates})
                break
            x = target["rect"][0] + target["rect"][2] / 2
            y = target["rect"][1] + target["rect"][3] / 2
            for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
                cdp.call("Input.dispatchMouseEvent", {
                    "type": event_type, "x": x, "y": y,
                    "button": "left", "clickCount": 1})
            time.sleep(0.6)
            after = surface(cdp)
            results.append({"step": step, "ok": True,
                            "changed": (before["path"] != after["path"]
                                        or before["counts"] != after["counts"])})
        emit({"results": results,
              "ok": all(item.get("ok") for item in results)})
    elif command == "desktop":
        emit(desktop("list"))
    elif command == "desktop_find":
        emit(desktop("find", parsed["text"]))
    elif command == "desktop_act":
        emit(desktop("act", parsed["text"]))
    elif command == "surface_run":
        emit(surface_run(parsed["steps"]))
    elif command == "heal_image":
        emit(heal_image(parsed["path"]))
    elif command == "console":
        cdp.call("Runtime.enable")
        cdp.call("Log.enable")
        emit(_cap_log_value(cdp.evaluate(
            "(()=>{return window.__eliteConsole||'no buffer'})()")))
    elif command == "avatar_test":
        cdp.call("Emulation.setDeviceMetricsOverride", {
            "width": 1400, "height": 900, "deviceScaleFactor": 1, "mobile": False})
        time.sleep(1)
        print("before", cdp.evaluate(
            "innerWidth+' slot='+getComputedStyle(document.querySelector('.header-profile-slot')).display"))
        center = cdp.evaluate(
            "(()=>{const r=document.querySelector('[data-geist-menu-button]')"
            ".getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
        print("center", center)
        for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
            cdp.call("Input.dispatchMouseEvent", {
                "type": event_type, "x": center[0], "y": center[1],
                "button": "left", "clickCount": 1})
        time.sleep(2)
        print("sign", cdp.evaluate(
            "(()=>{const els=[...document.querySelectorAll('*')]"
            ".filter(e=>e.children.length===0&&e.textContent.trim()==='Sign in');"
            "return els.map(e=>{let p=e;const chain=[];"
            "for(let i=0;i<5&&p;i++){chain.push(p.tagName+'.'+(p.className||'')"
            ".toString().slice(0,60)+' #'+(p.id||''));p=p.parentElement}"
            "return chain.join(' < ')}).join(' | ')})()"))
        print("after", cdp.evaluate(
            "(()=>{const m=document.querySelector('#elite-lang-menu');"
            "const c=document.querySelector('#elite-lang-card');"
            "const r=e=>{const b=e.getBoundingClientRect();"
            "return [b.x,b.y,b.width,b.height].join(',')};"
            "return 'display='+getComputedStyle(m).display+' menu='+r(m)+' card='+r(c)})()"))
        result = cdp.call("Page.captureScreenshot", {"format": "png"})
        _write_png(r"D:\illuminati-mcp\exe-avatar.png",
                   (result.get("result") or {}).get("data"))
        print("screenshot saved")
    elif command == "avatar_test2":
        cdp.call("Emulation.setDeviceMetricsOverride", {
            "width": 1400, "height": 900, "deviceScaleFactor": 1, "mobile": False})
        time.sleep(1)
        def query(selector):
            return cdp.evaluate(
                "(()=>{const e=document.querySelector(" + json.dumps(selector) + ");"
                "if(!e)return null;const r=e.getBoundingClientRect();"
                "return {rect:[r.x,r.y,r.width,r.height],"
                "display:getComputedStyle(e).display,"
                "state:e.getAttribute('data-state'),"
                "text:e.innerText?e.innerText.slice(0,120):''}})()")
        print("avatar", query("[data-geist-menu-button]"))
        print("menu_before", query("#profile-menu"))
        print("lang_before", query("#elite-lang-menu"))
        center = cdp.evaluate(
            "(()=>{const r=document.querySelector('[data-geist-menu-button]')"
            ".getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
        for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
            cdp.call("Input.dispatchMouseEvent", {
                "type": event_type, "x": center[0], "y": center[1],
                "button": "left", "clickCount": 1})
            time.sleep(0.2)
        time.sleep(1.5)
        print("menu_after_mouse", query("#profile-menu"))
        print("menu_attrs", cdp.evaluate(
            "(()=>{const e=document.querySelector('#profile-menu');"
            "return e?Object.fromEntries([...e.attributes].map(a=>[a.name,a.value])):null})()"))
        print("menu_parent", cdp.evaluate(
            "(()=>{const e=document.querySelector('#profile-menu');"
            "const p=e&&e.parentElement;return p?{tag:p.tagName,id:p.id,"
            "class:p.className.toString().slice(0,100),"
            "attrs:Object.fromEntries([...p.attributes].map(a=>[a.name,a.value]))}:null})()"))
        print("lang_after_mouse", query("#elite-lang-menu"))
        print("card_after_mouse", query("#elite-lang-card"))
        center = cdp.evaluate(
            "(()=>{const r=document.querySelector('#elite-lang-card button')"
            ".getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
        for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
            cdp.call("Input.dispatchMouseEvent", {
                "type": event_type, "x": center[0], "y": center[1],
                "button": "left", "clickCount": 1})
            time.sleep(0.2)
        time.sleep(1.5)
        print("lang_list_after_click", query("#elite-lang-card ul"))
        print("menu_still_open", query("#profile-menu"))
        cdp.evaluate("document.querySelector('[data-geist-menu-button]').click()")
        time.sleep(1.5)
        print("menu_after_elclick", query("#profile-menu"))
        print("lang_after_elclick", query("#elite-lang-menu"))

    elif command == "cursor_on":
        uri = "/assets/windows-cursor.png"
        print(json.dumps(cdp.evaluate(
            "(()=>{document.getElementById('elite-virtual-cursor')?.remove();"
            "const c=document.createElement('img');c.id='elite-virtual-cursor';"
            "c.src=" + json.dumps(uri) + ";"
            "c.style.cssText='position:fixed;left:0;top:0;width:32px;height:32px;"
            "z-index:2147483647;pointer-events:none';"
            "document.body.appendChild(c);"
            "window.__eliteCursorMove=(e)=>{c.style.transform="
            "`translate(${e.clientX}px,${e.clientY}px)`};"
            "window.addEventListener('mousemove',window.__eliteCursorMove,true);"
            "return 'cursor on'})()")))
    elif command == "cursor_off":
        print(json.dumps(cdp.evaluate(
            "(()=>{document.getElementById('elite-virtual-cursor')?.remove();"
            "if(window.__eliteCursorMove)"
            "window.removeEventListener('mousemove',window.__eliteCursorMove,true);"
            "return 'cursor off'})()")))
    else:
        raise SystemExit("unknown command")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
