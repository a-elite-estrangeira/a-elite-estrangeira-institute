#!/usr/bin/env python3
from __future__ import annotations
import base64
import binascii
import hashlib
import json
import math
import copy
import os
import re
import sys
import tempfile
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
  desktop_find <text|selector> native element by name or 9-axis selector
  desktop_act <text|selector>  invoke native element, verify, retry if stale
  desktop_set <text|selector> <value>  set native element value, verify
  resume_swap <base64-json>    swap resume files in rings, JSONL events
  surface_run <base64-json>    run surface steps, verify each on disk
  heal_image <template.png> [top_n]  ranked template matches (pure python)
  cursor_on | cursor_off       virtual cursor overlay
  avatar_test | avatar_test2   legacy avatar/menu probes

environment:
  ELITE_CDP_PORT       loopback CDP port, default 9222 (1-65535)
  ELITE_CDP_TIMEOUT    total deadline per CDP call, default 30 (0.1-300)
  ELITE_CDP_URL_MATCH  only pick a page target whose URL contains this
  ELITE_DESKTOP_CACHE_TTL    desktop branch cache seconds, default 30 (0=off)
  ELITE_DESKTOP_CACHE_PATH   desktop branch cache file (default: system temp)
  ELITE_DESKTOP_BRANCH_MAX_NODES  per-window node cap, default 1500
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
    "desktop_set": (2, 2), "resume_swap": (1, 1),
    "surface_run": (1, 1),
    "heal_image": (1, 2),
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
    if command in ("desktop_find", "desktop_act", "desktop_set"):
        parsed["text"] = _check_text_arg("text", args[0], 500)
    if command == "desktop_set":
        if len(args[1]) > 4096 or "\x00" in args[1]:
            raise ValueError("value longer than 4096 chars or contains NUL")
        parsed["value"] = args[1]
    elif command == "resume_swap":
        _check_text_arg("resume_swap argument", args[0],
                        MAX_EXPRESSION_CHARS)
        try:
            payload = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
            raise ValueError(f"resume_swap argument is not base64 JSON: {exc}")
        files = payload.get("files") if isinstance(payload, dict) else None
        if not isinstance(files, list) or not 1 <= len(files) <= 8 \
                or not all(isinstance(item, str) and item.strip()
                           and len(item) <= 1024 and "\x00" not in item
                           for item in files):
            raise ValueError(
                "resume_swap files must be a list of 1-8 file paths")
        parsed["files"] = files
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
        if command == "heal_image":
            parsed["top_n"] = 5
            if len(args) == 2:
                try:
                    top_n = int(args[1], 10)
                except ValueError:
                    raise ValueError(
                        f"heal_image top_n must be an integer: {args[1]!r}")
                if not 1 <= top_n <= 20:
                    raise ValueError(
                        f"heal_image top_n out of range 1-20: {top_n}")
                parsed["top_n"] = top_n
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


PHASES = ("Planning", "Collection", "Processing", "Analysis",
          "Dissemination")
DESKTOP_ACT_MAX_ATTEMPTS = 3
DESKTOP_MAX_NODES = 4000
DESKTOP_BRANCH_MAX_NODES = 1500
DESKTOP_MAX_DEPTH = 14
DESKTOP_SCOPED_MAX_DEPTH = 24
DESKTOP_MAX_FOUND = 50
DESKTOP_CACHE_TTL_DEFAULT = 30.0
DESKTOP_CACHE_MAX_BYTES = 8 * 1024 * 1024
_DESKTOP_BRANCH_CACHE = {}
SURFACE_RENAME_MAX_ATTEMPTS = 4
HEAL_IMAGE_TIE_EPSILON = 0.001
HEAL_IMAGE_THRESHOLD = 0.9


class PhaseLog:
    def __init__(self):
        self.entries = []

    def record(self, phase, ok, detail="", **checks):
        entry = {"phase": phase,
                 "status": "ok" if ok else "failed",
                 "detail": _cap_str(detail, 500)}
        entry.update(checks)
        self.entries.append(entry)
        return ok

    def skip_remaining(self, after_phase, reason):
        start = PHASES.index(after_phase) + 1
        for phase in PHASES[start:]:
            if phase not in [entry["phase"] for entry in self.entries]:
                self.entries.append({"phase": phase, "status": "skipped",
                                     "detail": _cap_str(reason, 500)})

    def as_list(self):
        return list(self.entries)

    def all_ok(self):
        return all(entry["status"] == "ok" for entry in self.entries)


def _catalog_module():
    here = os.path.dirname(os.path.abspath(__file__))
    if here not in sys.path:
        sys.path.insert(0, here)
    import element_catalog
    return element_catalog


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
$mode = $args[0]
$text = $env:ELITE_DESKTOP_ARG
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
      $info['childCount'] = (ChildrenOf $children[$i]).Count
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
    Start-Sleep -Milliseconds 600
    @{ ok = $acted; acted = $acted; dead = $dead; stale = $false;
       pattern = $patternName; before = $before } | ConvertTo-Json -Depth 4 -Compress
  }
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


def _run_desktop_ps(mode, arg=""):
    import subprocess
    try:
        env = dict(os.environ, ELITE_DESKTOP_ARG=arg)
        result = subprocess.run(
            ["powershell", "-NoProfile", "-ExecutionPolicy", "Bypass",
             "-Command", "& {\n" + DESKTOP_PS + "\n} " + mode],
            capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60,
            env=env)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 500)}
    out = (result.stdout or "").strip()
    if not out:
        return {"ok": False, "error": _cap_str(result.stderr or "", 500)}
    try:
        return json.loads(out[out.index("{"):], strict=False)
    except ValueError:
        return {"ok": False, "error": _cap_str(out, 500)}


def _as_list(value):
    if value is None:
        return []
    return value if isinstance(value, list) else [value]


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
             "enabled", "offscreen", "path")}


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
    raw = os.environ.get("ELITE_DESKTOP_CACHE_TTL", "")
    if not raw:
        return DESKTOP_CACHE_TTL_DEFAULT
    try:
        ttl = float(raw)
    except ValueError:
        return DESKTOP_CACHE_TTL_DEFAULT
    return ttl if math.isfinite(ttl) and ttl >= 0 else DESKTOP_CACHE_TTL_DEFAULT


def _desktop_branch_cap():
    raw = os.environ.get("ELITE_DESKTOP_BRANCH_MAX_NODES", "")
    try:
        cap = int(raw, 10) if raw else DESKTOP_BRANCH_MAX_NODES
    except ValueError:
        return DESKTOP_BRANCH_MAX_NODES
    return cap if 50 <= cap <= 20000 else DESKTOP_BRANCH_MAX_NODES


def _desktop_cache_path(cache_path=None):
    if cache_path:
        return cache_path
    env_path = os.environ.get("ELITE_DESKTOP_CACHE_PATH", "")
    if env_path:
        return env_path
    return os.path.join(tempfile.gettempdir(),
                        "elite-desktop-branch-cache.json")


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
                bool(window.get("offscreen")),
                int(window.get("childCount") or 0)]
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


def _collect_desktop_scoped(runner, catalog, shadow, phases, label, plan,
                            cache):
    listed = runner("windows", "")
    if not isinstance(listed, dict) \
            or not isinstance(listed.get("windows"), list):
        return "fallback", shadow, None, {}
    windows = [window for window in listed["windows"]
               if isinstance(window, dict)]
    hint = plan.get("windowHint")
    hinted = [index for index, window in enumerate(windows)
              if hint and _window_matches_hint(window, hint)]
    scoped = bool(hinted) and not plan.get("escapesBranch")
    element_hints = [str(item).lower()
                     for item in plan.get("elementHints") or [] if item]

    def relevance(index):
        window = windows[index]
        name = str(window.get("name") or "").lower()
        if index in hinted:
            return 0
        if any(item in name or name and name in item
               for item in element_hints):
            return 1
        return 2

    order = sorted(range(len(windows)), key=lambda i: (relevance(i), i))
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
    for index in order:
        window = windows[index]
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
        needed.append((index, key, signature, stub, cap, depth))
    results = {}
    if needed:
        request = json.dumps({
            "branchCap": branch_cap, "budget": DESKTOP_MAX_NODES,
            "requests": [
                {"index": index, "maxNodes": cap, "maxDepth": depth,
                 "runtimeId": str(windows[index].get("runtimeId") or "")}
                for index, _, _, _, cap, depth in needed]})
        batch = runner("branches", request)
        if isinstance(batch, dict) \
                and isinstance(batch.get("branches"), list):
            for item in batch["branches"]:
                if isinstance(item, dict) \
                        and isinstance(item.get("index"), int):
                    results[item["index"]] = item
        else:
            budget = DESKTOP_MAX_NODES
            for index, _, _, _, cap, depth in needed:
                if budget <= 0:
                    results[index] = {"index": index, "skipped": True,
                                      "truncated": True, "nodes": 0,
                                      "dead": 0}
                    continue
                single = runner("branch", json.dumps({
                    "index": index,
                    "runtimeId": str(windows[index].get("runtimeId") or ""),
                    "maxNodes": min(cap, budget), "maxDepth": depth}))
                results[index] = single if isinstance(single, dict) else {}
                budget -= max(int(results[index].get("nodes") or 0), 1)
    for index, key, signature, stub, cap, depth in needed:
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
        error = next((branches[index]["error"] for index in order
                      if branches[index].get("error")),
                     "branch collection failed")
        phases.record("Collection", False, f"{label}: {error}")
        return "error", None, None, {"error": error}
    raw_root = {"role": "element", "name": "Desktop", "class": "",
                "rect": [0, 0, 0, 0], "enabled": True, "offscreen": False,
                "path": "", "runtimeId": "",
                "children": [branches[index]["tree"]
                             for index in range(len(windows))]}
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
                {"path": str(index),
                 "name": _cap_str(windows[index].get("name") or "", 200),
                 "nodes": branches[index]["nodes"],
                 "dead": branches[index]["dead"],
                 "truncated": branches[index]["truncated"],
                 "maxDepth": branches[index].get("maxDepth", 0),
                 "cached": branches[index]["cached"],
                 "collected": branches[index]["collected"],
                 **({"error": branches[index]["error"]}
                    if branches[index].get("error") else {})}
                for index in range(len(windows))]}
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


RESUME_SCOPE = "//form[name='A Elite Estrangeira']"
RESUME_MAX_BYTES = 2 * 1024 * 1024
RESUME_STOP_MARKERS = ("checkpoint", "sign in", "log in", "login")
RESUME_JOBS_SELECTORS = (
    RESUME_SCOPE + "//link[name='Jobs']",
    RESUME_SCOPE + "//link[name*='Jobs']",
    RESUME_SCOPE + "//listitem[name='Jobs']//link",
)
RESUME_PREFERENCES_SELECTORS = (
    RESUME_SCOPE + "//link[name='Preferences']",
    RESUME_SCOPE + "//button[name='Preferences']",
    RESUME_SCOPE + "//listitem[name='Preferences']//link",
    RESUME_SCOPE + "//*[name='Preferences']",
)
RESUME_DATA_SELECTORS = (
    RESUME_SCOPE + "//link[name='Resumes and application data']",
    RESUME_SCOPE + "//button[name='Resumes and application data']",
    RESUME_SCOPE + "//link[name*='Resumes and application data']",
    RESUME_SCOPE + "//*[name='Resumes and application data']",
)
RESUME_UPLOAD_SELECTORS = (
    RESUME_SCOPE + "//button[name='Upload resume']",
    RESUME_SCOPE + "//button[name='Upload']",
    RESUME_SCOPE + "//link[name='Upload resume']",
    RESUME_SCOPE + "//link[name='Upload']",
    RESUME_SCOPE + "//*[name='Upload resume']",
    RESUME_SCOPE + "//*[name='Upload']",
)
RESUME_DIALOG_EDIT_SELECTORS = (
    "//form[name='Open']//text[name*='File name']",
    "//form[name='Open']//combobox[name*='File name']",
    "//form[name='Abrir']//text[name*='Nome do arquivo']",
    "//form[name='Abrir']//combobox[name*='Nome do arquivo']",
    "//text[name*='File name']",
    "//combobox[name*='File name']",
    "//text[name*='Nome do arquivo']",
    "//combobox[name*='Nome do arquivo']",
)
RESUME_DIALOG_OPEN_SELECTORS = (
    "//form[name='Open']//button[name='Open']",
    "//form[name='Abrir']//button[name='Abrir']",
    "//button[name='Open']",
    "//button[name='Abrir']",
)


def _resume_pdf_names(names):
    found = []
    seen = set()
    pattern = re.compile(
        r"([A-Za-z0-9][A-Za-z0-9 ._\-()\[\]]*?\.pdf)\b", re.IGNORECASE)
    for name in names or []:
        for match in pattern.finditer(str(name or "")):
            filename = match.group(1).strip()
            key = filename.lower()
            if filename and key not in seen:
                seen.add(key)
                found.append(filename)
    return found


def _resume_stop_marker(names):
    for marker in RESUME_STOP_MARKERS:
        pattern = re.compile(r"\b" + re.escape(marker) + r"\b",
                             re.IGNORECASE)
        if any(pattern.search(str(name or "")) for name in names or []):
            return marker
    return None


def _validate_resume_files(files):
    if not isinstance(files, list) or not 1 <= len(files) <= 8:
        raise ValueError("files must be a list of 1-8 file paths")
    validated = []
    for item in files:
        if not isinstance(item, str) or not item.strip() \
                or len(item) > 1024 or "\x00" in item:
            raise ValueError(f"invalid resume file path: {item!r}")
        path = os.path.abspath(item)
        if not path.lower().endswith(".pdf"):
            raise ValueError(f"resume file is not a .pdf: {path}")
        if not os.path.isfile(path):
            raise ValueError(f"resume file does not exist: {path}")
        size = os.path.getsize(path)
        if size <= 0:
            raise ValueError(f"resume file is empty: {path}")
        if size >= RESUME_MAX_BYTES:
            raise ValueError(
                f"resume file is not under 2MB: {path} ({size} bytes)")
        validated.append({"path": path,
                          "filename": os.path.basename(path),
                          "bytes": size})
    return validated


class _ResumeFailure(Exception):
    def __init__(self, error, ring, stop=None):
        super().__init__(error)
        self.error = _cap_str(error, 500)
        self.ring = ring
        self.stop = stop


def resume_swap(files, desktop_fn=None, emit_event=None, runner=None,
                cache_path=None, sleep=time.sleep, clock=time.monotonic,
                wait_timeout=45.0, poll_interval=0.5):
    if desktop_fn is None:
        def desktop_fn(mode, text, value=None, fresh=False):
            return desktop(mode, text, runner=runner,
                           cache_path=cache_path, value=value, fresh=fresh)
    if emit_event is None:
        def emit_event(event):
            print(json.dumps(event, ensure_ascii=False), flush=True)
    started = clock()
    rings = []
    initial = {"pdfs": [], "on_page": False}

    def elapsed_ms(since=None):
        return int(round((clock() - (started if since is None else since))
                         * 1000))

    def find(selector, fresh=False):
        result = desktop_fn("find", selector, fresh=fresh)
        return result if isinstance(result, dict) else {
            "ok": False, "found": [], "total": 0}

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
        stop = None
        for position, marker in enumerate(RESUME_STOP_MARKERS):
            result = find(f"{RESUME_SCOPE}//*[name*='{marker}']",
                          fresh=position == 0)
            stop = _resume_stop_marker(names_of(result))
            if stop:
                break
        pdfs = _resume_pdf_names(names_of(
            find(RESUME_SCOPE + "//*[name*='.pdf']")))
        upload, _ = first_selector(RESUME_UPLOAD_SELECTORS)
        heading = total_of(find(
            RESUME_SCOPE
            + "//text[name='Resumes and application data']")) > 0
        on_page = heading or bool(
            upload and ("Upload resume" in upload or pdfs))
        return {"stop": stop, "pdfs": pdfs, "upload": upload,
                "heading": heading, "on_page": on_page}

    def check_stop(state, ring):
        if state.get("stop"):
            raise _ResumeFailure(
                f"stop declared: {state['stop']} surface detected",
                ring, stop=state["stop"])

    def wait_for(label, predicate, ring):
        deadline = clock() + wait_timeout
        while True:
            value = predicate()
            if value:
                return value
            if clock() >= deadline:
                raise _ResumeFailure(
                    f"timed out waiting for {label}", ring)
            sleep(poll_interval)

    def act_selector(selector, label, ring):
        result = desktop_fn("act", selector)
        if not isinstance(result, dict) or not result.get("ok"):
            error = (result or {}).get("error") or "act failed"
            raise _ResumeFailure(f"{label}: {error}", ring)
        return result

    def act_first(selectors, label, ring):
        selector, _ = first_selector(selectors, fresh_first=True)
        if not selector:
            raise _ResumeFailure(f"{label} element not found", ring)
        return act_selector(selector, label, ring)

    try:
        validated = _validate_resume_files(files)
    except ValueError as exc:
        return {"ok": False, "error": _cap_str(exc, 500), "ring": 0,
                "rings": rings, "elapsed_ms": elapsed_ms()}
    try:
        state = read_state()
        initial = {"pdfs": state["pdfs"], "on_page": state["on_page"]}
        check_stop(state, 1)
        if not state["on_page"]:
            act_first(RESUME_JOBS_SELECTORS, "Jobs link", 1)

            def after_jobs():
                current = read_state()
                check_stop(current, 1)
                if current["on_page"]:
                    return current
                selector, _ = first_selector(
                    RESUME_PREFERENCES_SELECTORS)
                if selector:
                    current["preferences"] = selector
                    return current
                return None

            state = wait_for("Preferences", after_jobs, 1)
            if not state["on_page"]:
                act_selector(state["preferences"], "Preferences", 1)

                def after_preferences():
                    current = read_state()
                    check_stop(current, 1)
                    if current["on_page"]:
                        return current
                    selector, _ = first_selector(RESUME_DATA_SELECTORS)
                    if selector:
                        current["data"] = selector
                        return current
                    return None

                state = wait_for("Resumes and application data",
                                 after_preferences, 1)
                if not state["on_page"]:
                    act_selector(state["data"],
                                 "Resumes and application data", 1)

                    def on_resumes_page():
                        current = read_state()
                        check_stop(current, 1)
                        return current if current["on_page"] else None

                    state = wait_for("resumes page", on_resumes_page, 1)
        for ring, item in enumerate(validated, 1):
            ring_started = clock()
            state = read_state()
            check_stop(state, ring)
            if not state["on_page"] or not state["upload"]:
                raise _ResumeFailure(
                    "upload control not found on resumes page", ring)
            act_selector(state["upload"], "Upload resume", ring)
            edit_selector = wait_for(
                "file dialog",
                lambda: first_selector(RESUME_DIALOG_EDIT_SELECTORS,
                                       fresh_first=True)[0],
                ring)
            result = desktop_fn("set", edit_selector, value=item["path"])
            if not isinstance(result, dict) or not result.get("ok"):
                error = (result or {}).get("error") or "set failed"
                raise _ResumeFailure(f"File name set: {error}", ring)
            if result.get("verified") is False:
                raise _ResumeFailure(
                    "File name value was not verified", ring)
            act_first(RESUME_DIALOG_OPEN_SELECTORS, "Open button", ring)

            def filename_visible():
                current = read_state()
                check_stop(current, ring)
                visible = item["filename"].lower() in [
                    name.lower() for name in current["pdfs"]]
                if not visible:
                    return None
                dialog, _ = first_selector(RESUME_DIALOG_EDIT_SELECTORS)
                return None if dialog else current

            wait_for(f"filename {item['filename']} on page",
                     filename_visible, ring)
            event = {"event": "ring", "ring": ring,
                     "file": item["path"],
                     "filename": item["filename"],
                     "verified": item["filename"],
                     "elapsed_ms": elapsed_ms(ring_started)}
            rings.append(event)
            emit_event(event)
        return {"ok": True, "rings": rings,
                "attached": validated[-1]["filename"],
                "initial": initial,
                "elapsed_ms": elapsed_ms()}
    except _ResumeFailure as exc:
        result = {"ok": False, "error": exc.error, "ring": exc.ring,
                  "rings": rings, "initial": initial,
                  "elapsed_ms": elapsed_ms()}
        if exc.stop:
            result["stop"] = exc.stop
        return result
    except Exception as exc:
        return {"ok": False,
                "error": _cap_str(f"{type(exc).__name__}: {exc}", 500),
                "ring": len(rings) + 1, "rings": rings,
                "elapsed_ms": elapsed_ms()}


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


def rank_template_matches(screen, screen_width, screen_height,
                          template, template_width, template_height,
                          top_n=5, step=2, sample_step=2):
    if template_width > screen_width or template_height > screen_height:
        return []
    scored = []
    for y in range(0, screen_height - template_height + 1, step):
        for x in range(0, screen_width - template_width + 1, step):
            diff = 0
            count = 0
            for ty in range(0, template_height, sample_step):
                srow = (y + ty) * screen_width + x
                trow = ty * template_width
                for tx in range(0, template_width, sample_step):
                    diff += abs(screen[srow + tx] - template[trow + tx])
                    count += 1
            score = 1.0 - (diff / max(count, 1)) / 255.0
            scored.append((score, x, y))
            if len(scored) >= 50000:
                scored.sort(reverse=True)
                scored = scored[:5000]
    scored.sort(reverse=True)
    candidates = []
    for score, x, y in scored:
        overlaps = any(
            abs(x - kept["rect"][0]) < template_width
            and abs(y - kept["rect"][1]) < template_height
            for kept in candidates)
        if overlaps:
            continue
        candidates.append({
            "rank": len(candidates) + 1,
            "score": round(score, 4),
            "rect": [x, y, template_width, template_height],
            "center": [x + template_width // 2,
                       y + template_height // 2],
        })
        if len(candidates) >= top_n:
            break
    return candidates


def heal_image(template_path, top_n=5, screen_path=None):
    phases = PhaseLog()
    if not isinstance(top_n, int) or isinstance(top_n, bool) \
            or not 1 <= top_n <= 20:
        phases.record("Planning", False,
                      f"top_n out of range 1-20: {top_n!r}")
        phases.skip_remaining("Planning", "planning check failed")
        return {"ok": False, "error": "top_n out of range 1-20",
                "candidates": [], "ambiguous": False,
                "phases": phases.as_list()}
    try:
        tw, th, template = _read_png(template_path)
    except (OSError, CdpError) as exc:
        phases.record("Planning", False, f"template unreadable: {exc}")
        phases.skip_remaining("Planning", "planning check failed")
        return {"ok": False, "error": _cap_str(exc, 500),
                "candidates": [], "ambiguous": False,
                "phases": phases.as_list()}
    phases.record("Planning", True,
                  f"template {tw}x{th}, top {top_n} candidates",
                  topN=top_n, threshold=HEAL_IMAGE_THRESHOLD,
                  tieEpsilon=HEAL_IMAGE_TIE_EPSILON)
    if screen_path is None:
        import subprocess
        import tempfile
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
             "-Command", ps], capture_output=True, text=True, encoding="utf-8", errors="replace", timeout=60)
        if result.returncode != 0 or not os.path.exists(shot):
            phases.record("Collection", False,
                          _cap_str(result.stderr, 500) or "no screenshot")
            phases.skip_remaining("Collection", "collection failed")
            return {"ok": False, "error": _cap_str(result.stderr, 500),
                    "candidates": [], "ambiguous": False,
                    "phases": phases.as_list()}
        screen_path = shot
    try:
        sw, sh, screen = _read_png(screen_path)
    except (OSError, CdpError) as exc:
        phases.record("Collection", False, f"screen unreadable: {exc}")
        phases.skip_remaining("Collection", "collection failed")
        return {"ok": False, "error": _cap_str(exc, 500),
                "candidates": [], "ambiguous": False,
                "phases": phases.as_list()}
    phases.record("Collection", True, f"screen {sw}x{sh} collected",
                  screen=[sw, sh])
    candidates = rank_template_matches(screen, sw, sh, template, tw, th,
                                       top_n=top_n)
    phases.record("Processing", True,
                  f"{len(candidates)} non-overlapping candidate(s) scored",
                  candidates=len(candidates))
    if not candidates:
        phases.record("Analysis", False,
                      "template larger than screen or no position scored")
        phases.record("Dissemination", True, "empty ranking reported")
        return {"ok": False, "score": 0.0, "rect": None, "center": None,
                "screen": [sw, sh], "candidates": [],
                "ambiguous": False, "confident": False,
                "actionable": False,
                "actionRefusal": "no candidate scored",
                "tieMargin": None, "phases": phases.as_list()}
    best = candidates[0]
    tie_margin = None
    ambiguous = False
    if len(candidates) > 1:
        tie_margin = round(best["score"] - candidates[1]["score"], 4)
        ambiguous = tie_margin <= HEAL_IMAGE_TIE_EPSILON
    ok = best["score"] >= HEAL_IMAGE_THRESHOLD
    phases.record(
        "Analysis", True,
        f"best score {best['score']}"
        + (f"; tie/ambiguity with rank 2 (margin {tie_margin})"
           if ambiguous else
           f"; margin over rank 2: {tie_margin}"),
        ambiguous=ambiguous, tieMargin=tie_margin)
    phases.record("Dissemination", True,
                  f"top {len(candidates)} candidate(s) reported")
    confident = ok and not ambiguous
    return {"ok": ok, "confident": confident, "actionable": confident,
            "actionRefusal": None if confident else (
                "ambiguous tie between top candidates" if ambiguous
                else "best score below threshold"),
            "score": best["score"], "rect": best["rect"],
            "center": best["center"], "screen": [sw, sh],
            "candidates": candidates, "ambiguous": ambiguous,
            "tieMargin": tie_margin, "topN": top_n,
            "phases": phases.as_list()}


def heal_image_act(template_path, click, top_n=5, screen_path=None):
    result = heal_image(template_path, top_n=top_n, screen_path=screen_path)
    if not result.get("confident") or not result.get("center"):
        return {"ok": False, "acted": False, "refused": True,
                "ambiguous": bool(result.get("ambiguous")),
                "confident": False,
                "tieMargin": result.get("tieMargin"),
                "candidates": result.get("candidates") or [],
                "error": result.get("actionRefusal")
                or result.get("error")
                or "heal_image result is not confident enough to act"}
    center = result["center"]
    click(center)
    return {"ok": True, "acted": True, "refused": False,
            "ambiguous": False, "confident": True,
            "tieMargin": result.get("tieMargin"),
            "score": result.get("score"), "rect": result.get("rect"),
            "center": center,
            "candidates": result.get("candidates") or []}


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
                       "desktop_act", "desktop_set", "resume_swap",
                       "heal_image", "surface_run"):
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
    elif command == "desktop_set":
        emit(desktop("set", parsed["text"], value=parsed["value"]))
    elif command == "resume_swap":
        result = resume_swap(parsed["files"])
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "surface_run":
        emit(surface_run(parsed["steps"]))
    elif command == "heal_image":
        emit(heal_image(parsed["path"], parsed.get("top_n", 5)))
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
