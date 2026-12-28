#!/usr/bin/env python3
from __future__ import annotations
import base64
import binascii
import hashlib
import json
import math
import copy
import os
import pathlib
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
  console                      print window.__console buffer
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
  job_search <base64-json>     search jobs and apply in rings, JSONL events
  dwb_scan_history <base64-json> record scan history counts in the database
  security_kpi_event <base64-json> record or count security kpi events
  log_event <base64-json>      record an institute log event
  database_status [base64-json]  local database readiness and services
  database_start [base64-json]   start local database, wait until ready
  surface_run <base64-json>    run surface steps, verify each on disk
  heal_image <template.png> [top_n]  ranked template matches (pure python)
  cursor_on | cursor_off       virtual cursor overlay
  avatar_test | avatar_test2   legacy avatar/menu probes

environment:
  CDP_PORT       loopback CDP port, default 9222 (1-65535)
  CDP_TIMEOUT    total deadline per CDP call, default 30 (0.1-300)
  CDP_URL_MATCH  only pick a page target whose URL contains this
  DESKTOP_CACHE_TTL    desktop branch cache seconds, default 30 (0=off)
  DESKTOP_CACHE_PATH   desktop branch cache file (default: system temp)
  DESKTOP_BRANCH_MAX_NODES  per-window node cap, default 1500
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
    "desktop_set": (2, 2), "resume_swap": (1, 1), "job_search": (1, 1),
    "dwb_scan_history": (1, 1), "security_kpi_event": (1, 1),
    "log_event": (1, 1),
    "database_status": (0, 1), "database_start": (0, 1),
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
    raw = os.environ.get("CDP_PORT", "9222")
    try:
        port = int(raw, 10)
    except (TypeError, ValueError):
        raise ValueError(f"CDP_PORT must be an integer, got {raw!r}")
    if not 1 <= port <= 65535:
        raise ValueError(f"CDP_PORT out of range 1-65535: {port}")
    return port


def _env_timeout() -> float:
    raw = os.environ.get("CDP_TIMEOUT", "30")
    try:
        timeout = float(raw)
    except (TypeError, ValueError):
        raise ValueError(f"CDP_TIMEOUT must be a number, got {raw!r}")
    if not math.isfinite(timeout) or not 0.1 <= timeout <= 300:
        raise ValueError(f"CDP_TIMEOUT out of range 0.1-300: {raw!r}")
    return timeout


def _url_match() -> str:
    match = os.environ.get("CDP_URL_MATCH", "")
    if len(match) > 500:
        raise ValueError("CDP_URL_MATCH longer than 500 chars")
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
        method = payload.get("method", "dialog")
        if method not in ("dialog", "drop"):
            raise ValueError("resume_swap method must be dialog or drop")
        parsed["method"] = method
    elif command == "job_search":
        _check_text_arg("job_search argument", args[0],
                        MAX_EXPRESSION_CHARS)
        try:
            payload = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
            raise ValueError(f"job_search argument is not base64 JSON: {exc}")
        parsed["job_search"] = validate_job_search(payload)
    elif command == "dwb_scan_history":
        _check_text_arg("dwb_scan_history argument", args[0],
                        MAX_EXPRESSION_CHARS)
        try:
            payload = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
            raise ValueError(f"dwb_scan_history argument is not base64 JSON: {exc}")
        parsed["dwb_scan_history"] = validate_dwb_scan_history(payload)
    elif command == "security_kpi_event":
        _check_text_arg("security_kpi_event argument", args[0],
                        MAX_EXPRESSION_CHARS)
        try:
            payload = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
            raise ValueError(
                f"security_kpi_event argument is not base64 JSON: {exc}")
        parsed["security_kpi_event"] = validate_security_kpi_event(payload)
    elif command == "log_event":
        _check_text_arg("log_event argument", args[0],
                        MAX_EXPRESSION_CHARS)
        try:
            payload = json.loads(base64.b64decode(
                args[0], validate=True).decode("utf-8"))
        except (binascii.Error, UnicodeDecodeError,
                ValueError) as exc:
            raise ValueError(
                f"log_event argument is not base64 JSON: {exc}")
        parsed["log_event"] = validate_log_event(payload)
    elif command in ("database_status", "database_start"):
        payload = {}
        if args:
            _check_text_arg(command + " argument", args[0],
                            MAX_EXPRESSION_CHARS)
            try:
                payload = json.loads(base64.b64decode(
                    args[0], validate=True).decode("utf-8"))
            except (binascii.Error, UnicodeDecodeError,
                    ValueError) as exc:
                raise ValueError(
                    f"{command} argument is not base64 JSON: {exc}")
        parsed["database_boot"] = validate_database_boot(payload)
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
  if (window.__record) return "already";
  window.__record = [];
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
  window.__recordClick = (event) => {
    const el = event.target.closest("button, a, input, select, textarea, [role]") || event.target;
    window.__record.push({ action: "click", role: roleOf(el), text: nameOf(el) });
  };
  window.__recordKey = (event) => {
    if (event.key === "Enter" || event.key === "Tab" || event.key === "Escape") {
      window.__record.push({ action: "key", key: event.key });
    }
  };
  document.addEventListener("click", window.__recordClick, true);
  document.addEventListener("keydown", window.__recordKey, true);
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


def _migrate_legacy_file(path):
    try:
        if path and not os.path.exists(path):
            legacy = os.path.join(os.path.dirname(path),
                                  "elite-" + os.path.basename(path))
            if os.path.exists(legacy):
                os.replace(legacy, path)
    except Exception:
        pass
    return path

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


RESUME_EXTERNAL_SCOPE = "//form[name*='LinkedIn - Brave']"
RESUME_EMBEDDED_SCOPE = "//form[name='A Elite Estrangeira']"
RESUME_SCOPE = RESUME_EXTERNAL_SCOPE
RESUME_MAX_BYTES = 2 * 1024 * 1024
RESUME_STOP_MARKERS = ("checkpoint", "sign in", "log in")
RESUME_MAX_ATTEMPTS = 3
RESUME_JOBS_URL = "https://www.linkedin.com/jobs/"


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


def _resume_pdf_names(names):
    found = []
    seen = set()
    pattern = re.compile(
        r"([A-Za-z0-9][A-Za-z0-9 ._\-()\[\]]*?\.pdf)\b", re.IGNORECASE)
    for name in names or []:
        for match in pattern.finditer(str(name or "")):
            filename = match.group(1).strip()
            filename = re.sub(r"^(?:PDF|Download)\s+", "", filename,
                              flags=re.IGNORECASE)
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


def _brave_exe():
    candidates = []
    env_exe = os.environ.get("BRAVE_EXE")
    if env_exe:
        candidates.append(env_exe)
    for var in ("ProgramFiles", "ProgramFiles(x86)", "LOCALAPPDATA"):
        base = os.environ.get(var)
        if base:
            candidates.append(os.path.join(
                base, "BraveSoftware", "Brave-Browser", "Application",
                "brave.exe"))
    for candidate in candidates:
        if os.path.isfile(candidate):
            return candidate
    return None


def _brave_profile_dir():
    here = os.path.dirname(os.path.abspath(__file__))
    metadata = os.path.join(
        here, "..", "..", "browser-data", "imported", "brave-personal",
        "import.json")
    try:
        with open(metadata, encoding="utf-8") as handle:
            profile_dir = json.load(handle).get("profile_dir")
    except (OSError, ValueError):
        return None
    if profile_dir == "Default" or str(profile_dir).startswith("Profile "):
        return profile_dir
    return None


def _launch_external_brave():
    exe = _brave_exe()
    profile_dir = _brave_profile_dir()
    if not exe or not profile_dir:
        return {"ok": False,
                "error": "brave executable or imported profile not found"}
    import subprocess
    try:
        subprocess.Popen(
            [exe, f"--profile-directory={profile_dir}", "--new-window",
             RESUME_JOBS_URL],
            stdin=subprocess.DEVNULL, stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL, close_fds=True)
    except OSError as exc:
        return {"ok": False, "error": _cap_str(exc, 300)}
    return {"ok": True, "profile_dir": profile_dir}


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


JOB_SCOPE = RESUME_EXTERNAL_SCOPE
JOB_PROFILE_TERMS = (
    "elixir", "phoenix", "rust", "surface automation", "automation",
    "security", "detection", "siem", "technical leadership", "remote",
)
JOB_FILTER_VALUES = {
    "date_posted": ("any_time", "past_24_hours", "past_week", "past_month"),
    "experience_level": ("entry_level", "senior", "manager",
                         "director", "executive"),
    "job_type": ("full_time", "part_time", "contract",
                 "internship", "volunteer"),
    "remote": ("on_site", "remote", "hybrid"),
    "sort_by": ("most_relevant", "most_recent"),
}
JOB_FILTER_LABELS = {
    "date_posted": {
        "any_time": ("Any time", "Qualquer momento"),
        "past_24_hours": ("Past 24 hours", "Últimas 24 horas"),
        "past_week": ("Past week", "Última semana"),
        "past_month": ("Past month", "Último mês"),
    },
    "experience_level": {
        "entry_level": ("Entry-level", "Entry level", "Júnior"),
        "senior": ("Senior", "Sênior"),
        "manager": ("Manager", "Gerente"),
        "director": ("Director", "Diretor"),
        "executive": ("Executive", "Executivo"),
    },
    "job_type": {
        "full_time": ("Full-time", "Tempo integral"),
        "part_time": ("Part-time", "Meio período"),
        "contract": ("Contract", "Contrato"),
        "internship": ("Internship", "Estágio"),
        "volunteer": ("Volunteer", "Voluntário"),
    },
    "remote": {
        "on_site": ("On-site", "Presencial"),
        "remote": ("Remote", "Remoto"),
        "hybrid": ("Hybrid", "Híbrido"),
    },
    "sort_by": {
        "most_relevant": ("Most relevant", "Mais relevantes"),
        "most_recent": ("Most recent", "Mais recentes"),
    },
    "easy_apply": {True: ("Easy Apply", "Candidatura simplificada")},
    "under_10_applicants": {
        True: ("Under 10 applicants", "Menos de 10 candidatos")},
}
JOB_PHASES = ("all", "configure_filters", "search", "collect", "apply")
JOB_FILTER_CHIPS = {
    "date_posted": ("Filter by Date posted",),
    "remote": ("Filter by Workplace type",),
    "experience_level": ("Filter by Experience level",),
    "job_type": ("Filter by Employment type",),
}
JOB_MAX_ATTEMPTS = 3
JOB_APPLY_MAX_ATTEMPTS = 3
JOB_APPLY_MAX_STEPS = 14
JOB_CHROME = {
    "jobs", "search", "all filters", "todos os filtros", "easy apply",
    "candidatura simplificada", "apply", "candidatar-se", "save", "salvar",
    "share", "compartilhar", "next", "avançar", "back", "voltar",
    "review", "revisar", "submit application", "enviar candidatura",
    "date posted", "data de publicação", "experience level",
    "nível de experiência", "job type", "tipo de vaga", "remote",
    "sort by", "ordenar por", "most relevant", "mais relevantes",
    "most recent", "mais recentes", "preferences", "preferências",
    "home", "início", "my network", "minha rede", "messaging",
    "mensagens", "notifications", "notificações", "me", "eu",
    "for business", "job search", "search jobs", "location",
    "city, state, or zip code", "show results", "exibir resultados",
    "clear all", "limpar tudo", "done", "concluir", "dismiss",
    "close", "fechar", "application sent", "candidatura enviada",
    "applied", "candidatura realizada", "promoted", "promovido",
    "actively recruiting", "recrutando ativamente",
    "describe the job you want", "jobs filters", "sign in", "log in",
    "checkpoint", "security checkpoint", "filter by jobs",
    "filter by date posted", "filter by company",
    "filter by easy apply", "filter by workplace type",
    "filter by experience level", "filter by employment type",
    "filter by under 10 applicants", "filter by verified",
    "how ai search works", "are these results helpful?",
    "is this information helpful?",
    "your feedback helps us improve search results.", "0 notifications",
    "we had trouble finding exact matches, but here are results that "
    "share similar criteria with your search.",
}
JOB_POSTED = re.compile(
    r"^(\d+\s*(minute|hour|day|week|month)s?\s+ago|just now|"
    r"reposted\b.*|há\s+.+|agora mesmo)$", re.IGNORECASE)
JOB_RESULTS_COUNT = re.compile(
    r"([\d][\d.,]*)\s*(results|resultados)\b", re.IGNORECASE)
JOB_QUESTION = re.compile(
    r"(\?|how many years|years of experience|salary|expected pay|"
    r"compensation|authorized to work|work authorization|visa|"
    r"sponsorship|notice period|anos de experiência|salário|"
    r"autorização de trabalho|pretensão)", re.IGNORECASE)
JOB_CONFIRMATIONS = (
    "application sent", "your application was sent",
    "candidatura enviada", "sua candidatura foi enviada",
)
JOB_STAGE = re.compile(
    r"(?:step|etapa|page|página)?\s*(\d+)\s*(?:/|of|de)\s*(\d+)"
    r"\s*(?:pages|páginas|steps|etapas)?\b", re.IGNORECASE)
JOB_TRACKER_COUNT = re.compile(
    r"^(saved|in progress|applied|interview|archived|salvas|"
    r"em andamento|candidaturas|entrevista|arquivadas)"
    r"\s*[·•.\-:]?\s*(\d+)$", re.IGNORECASE)


def parse_modal_stage(names):
    for name in names or []:
        text = str(name).strip()
        if len(text) > 40:
            continue
        match = JOB_STAGE.fullmatch(text)
        if match:
            stage, total = int(match.group(1)), int(match.group(2))
            if 1 <= stage <= total <= 12:
                return {"stage": stage, "stage_total": total,
                        "label": f"{stage}/{total}"}
    return None


def parse_tracker_counts(names):
    counts = {}
    for name in names or []:
        match = JOB_TRACKER_COUNT.match(str(name).strip())
        if match:
            counts[match.group(1).lower()] = int(match.group(2))
    return counts


def _job_text(value, name, limit, required=False):
    if value is None:
        value = ""
    if not isinstance(value, str):
        raise ValueError(f"job_search {name} must be a string")
    text = value.strip()
    if required and not text:
        raise ValueError(f"job_search {name} must not be empty")
    if len(text) > limit or "\x00" in text or "\n" in text or "\r" in text:
        raise ValueError(f"job_search {name} is too long or invalid")
    return text


def _job_int(value, name, low, high, default):
    if value is None:
        return default
    if isinstance(value, bool) or not isinstance(value, int) \
            or not low <= value <= high:
        raise ValueError(
            f"job_search {name} must be an integer {low}-{high}")
    return value


def validate_job_search(payload):
    if not isinstance(payload, dict):
        raise ValueError("job_search payload must be an object")
    allowed = {"query", "location", "filters", "limit", "terms", "phase",
               "apply", "max_applications", "answers"}
    unknown = sorted(set(payload) - allowed)
    if unknown:
        raise ValueError(
            f"job_search keys not allowed: {', '.join(unknown)}")
    query = _job_text(payload.get("query"), "query", 120, required=True)
    location = _job_text(payload.get("location"), "location", 80)
    limit = _job_int(payload.get("limit"), "limit", 1, 50, 25)
    max_applications = _job_int(payload.get("max_applications"),
                                 "max_applications", 1, 10, 10)
    phase = payload.get("phase", "all")
    if phase not in JOB_PHASES:
        raise ValueError(
            f"job_search phase must be one of {', '.join(JOB_PHASES)}")
    apply_jobs = payload.get("apply", False)
    if not isinstance(apply_jobs, bool):
        raise ValueError("job_search apply must be a boolean")
    terms = payload.get("terms", list(JOB_PROFILE_TERMS))
    if not isinstance(terms, list) or not 1 <= len(terms) <= 24:
        raise ValueError("job_search terms must be a list of 1-24 terms")
    clean_terms = []
    for term in terms:
        text = _job_text(term, "term", 40, required=True).lower()
        if text not in clean_terms:
            clean_terms.append(text)
    raw_filters = payload.get("filters", {})
    if not isinstance(raw_filters, dict):
        raise ValueError("job_search filters must be an object")
    filter_keys = set(JOB_FILTER_VALUES) | {"easy_apply",
                                            "under_10_applicants"}
    unknown_filters = sorted(set(raw_filters) - filter_keys)
    if unknown_filters:
        raise ValueError(
            "job_search filters not allowed: "
            + ", ".join(unknown_filters))
    filters = {}
    for key, values in JOB_FILTER_VALUES.items():
        if key not in raw_filters:
            continue
        value = raw_filters[key]
        if key in ("date_posted", "sort_by"):
            if value not in values:
                raise ValueError(
                    f"job_search filter {key} must be one of "
                    + ", ".join(values))
            filters[key] = value
        else:
            if not isinstance(value, list) or len(value) > len(values) \
                    or any(item not in values for item in value) \
                    or len(set(value)) != len(value):
                raise ValueError(
                    f"job_search filter {key} must be a list drawn from "
                    + ", ".join(values))
            if value:
                filters[key] = list(value)
    for key in ("easy_apply", "under_10_applicants"):
        if key in raw_filters:
            if not isinstance(raw_filters[key], bool):
                raise ValueError(f"job_search filter {key} must be boolean")
            filters[key] = raw_filters[key]
    if apply_jobs and "easy_apply" not in filters:
        filters["easy_apply"] = True
    raw_answers = payload.get("answers", {})
    if not isinstance(raw_answers, dict) \
            or set(raw_answers) - {"phone", "location", "questions"}:
        raise ValueError(
            "job_search answers must be an object with "
            "phone/location/questions")
    answers = {}
    if raw_answers.get("phone"):
        answers["phone"] = _job_text(raw_answers["phone"], "phone", 32)
    if raw_answers.get("location"):
        answers["location"] = _job_text(
            raw_answers["location"], "location answer", 120)
    raw_questions = raw_answers.get("questions", {})
    if not isinstance(raw_questions, dict) \
            or len(raw_questions) > 12:
        raise ValueError(
            "job_search answers.questions must be an object of "
            "at most 12 question/answer pairs")
    questions = {}
    for question, answer in raw_questions.items():
        questions[_job_text(question, "question", 200, required=True)] = \
            _job_text(answer, "answer", 200, required=True)
    if questions:
        answers["questions"] = questions
    return {"query": query, "location": location, "filters": filters,
            "limit": limit, "terms": clean_terms, "phase": phase,
            "apply": apply_jobs, "max_applications": max_applications,
            "answers": answers}


def _job_segments(names):
    segments = []
    for name in names or []:
        for part in re.split(r"[\n\r]+|\s+·\s+|\s+\|\s+", str(name or "")):
            text = part.strip(" \t-–—")
            if text and (not segments or segments[-1] != text):
                segments.append(text)
    return segments


def _job_is_location(text):
    lowered = text.lower()
    if lowered in ("remote", "hybrid", "on-site", "remoto", "híbrido",
                   "presencial"):
        return True
    markers = ("(remote)", "(hybrid)", "(on-site)", "(remoto)",
               "(híbrido)", "(presencial)")
    if any(marker in lowered for marker in markers):
        return True
    return "," in text and len(text) <= 60 \
        and bool(re.search(r",\s*[A-Z]{2}\b", text))


JOB_TITLE_KEYWORDS = {
    "engineer", "developer", "manager", "architect", "lead",
    "specialist", "analyst", "designer", "scientist", "consultant",
    "administrator", "programmer", "devops", "sre", "full-stack",
    "fullstack", "backend", "back-end", "frontend", "front-end",
    "software", "engenheiro", "desenvolvedor", "especialista",
    "gerente", "líder", "arquiteto", "analista",
}
JOB_TITLE_PREFIX = {
    "senior", "sênior", "junior", "júnior", "pleno", "staff",
    "principal", "lead", "head", "software", "backend", "back-end",
    "frontend", "front-end", "full-stack", "fullstack", "platform",
    "data", "security", "cloud", "elixir", "phoenix", "rust",
    "python", "java", "react", "node", "devops", "site",
    "reliability", "systems", "network", "application", "product",
    "technical", "engineering", "de", "da", "do",
}
JOB_TITLE_CONTINUATION = JOB_TITLE_PREFIX | {
    "engineer", "developer", "manager", "architect", "i", "ii",
    "iii", "iv", "aws",
}
JOB_CARD_BUTTON = re.compile(
    r"^(?:Selected,\s*)?(?P<head>.+?)\s+Dismiss\s+.+?\s+job\s+"
    r"(?:Posted\s+)?(?P<tail>.+)$",
    re.IGNORECASE)
JOB_KNOWN_PLACES = {
    "são paulo", "rio de janeiro", "belo horizonte", "porto alegre",
    "new york", "san francisco", "los angeles", "buenos aires",
    "mexico city", "santa catarina", "rio grande do sul",
    "minas gerais", "distrito federal",
}
JOB_WORKPLACE = re.compile(
    r"\((Remote|Hybrid|On-site|Remoto|Híbrido|Presencial)\)\s*$",
    re.IGNORECASE)


def _split_title_company(head):
    tokens = head.split()
    keyword = None
    for position, token in enumerate(tokens):
        if re.sub(r"\([ao]\)$", "", token.strip(",").lower()) in JOB_TITLE_KEYWORDS:
            keyword = position
            break
    if tokens and re.sub(r"\([ao]\)$", "", tokens[0].strip(",").lower()) in JOB_TITLE_KEYWORDS:
        keyword = 0
    if keyword is None:
        return head.strip(), ""
    start = keyword
    while start > 0:
        previous = tokens[start - 1].strip("(),").lower()
        if previous in JOB_TITLE_PREFIX or "+" in tokens[start - 1]:
            start -= 1
        else:
            break
    if start > 0:
        return " ".join(tokens[start:]), " ".join(tokens[:start])
    end = keyword + 1
    while end < len(tokens):
        token = tokens[end]
        clean = re.sub(r"\([ao]\)$", "", token.strip(",").lower())
        if token.startswith("(") or clean in JOB_TITLE_CONTINUATION \
                or "+" in token or token.endswith(","):
            end += 1
        else:
            break
    return " ".join(tokens[:end]), " ".join(tokens[end:])


def _strip_location(text, min_keep=1):
    match = JOB_WORKPLACE.search(text)
    if not match:
        return text.strip(), ""
    workplace = match.group(0).strip()
    words = text[:match.start()].strip().split()
    if len(words) <= min_keep:
        return text.strip(), ""
    comma = next((position for position, word in enumerate(words)
                  if word.endswith(",")), None)
    if comma is not None:
        start = max(min_keep, comma - 1)
    elif len(words) - min_keep >= 3 and \
            " ".join(words[-3:]).lower() in JOB_KNOWN_PLACES:
        start = len(words) - 3
    elif len(words) - min_keep >= 2 and \
            " ".join(words[-2:]).lower() in JOB_KNOWN_PLACES:
        start = len(words) - 2
    else:
        start = len(words) - 1
    location = " ".join(words[start:]) + " " + workplace
    return " ".join(words[:start]), location


def _parse_card_button(name):
    match = JOB_CARD_BUTTON.match(str(name or "").strip())
    if not match:
        return None
    head = match.group("head").strip()
    tail = match.group("tail").strip()
    verified = "(verified job)" in head.lower()
    head = re.sub(r"\(Verified job\)", "", head,
                  flags=re.IGNORECASE).strip()
    head = re.sub(r"\s+", " ", head)
    title, company = _split_title_company(head)
    location = ""
    if company:
        company, location = _strip_location(company, min_keep=1)
        if not location:
            title, location = _strip_location(title, min_keep=1)
    else:
        title, location = _strip_location(title, min_keep=1)
    posted_match = re.match(
        r"(\d+\s*(?:minute|hour|day|week|month)s?\s+ago|just now|"
        r"viewed|reposted\b[^·]*)", tail, re.IGNORECASE)
    return {"title": title, "company": company, "location": location,
            "posted": posted_match.group(1).strip() if posted_match else "",
            "easy_apply": "easy apply" in tail.lower()
            or "candidatura simplificada" in tail.lower(),
            "applied": bool(re.search(r"\bapplied\b", tail,
                                      re.IGNORECASE)),
            "verified": verified}


def parse_job_cards(names):
    cards = []
    rest = []
    for name in names or []:
        card = _parse_card_button(name)
        if card and card["title"]:
            cards.append(card)
        else:
            rest.append(name)
    current = None

    def flush():
        nonlocal current
        if current and current["title"] and current["company"] \
                and current["location"] and (
                current["posted"] or current["easy_apply"]):
            cards.append(current)
        current = None

    def start(title):
        match = re.match(r"^(.{3,80}?)\s+at\s+(.{2,60})$", title)
        card = {"title": title, "company": "", "location": "",
                "posted": "", "easy_apply": False, "applied": False,
                "verified": False}
        if match and not _job_is_location(title):
            card["title"] = match.group(1).strip()
            card["company"] = match.group(2).strip()
        return card

    for segment in _job_segments(rest):
        lowered = segment.lower()
        if lowered in ("remote", "remoto", "hybrid", "híbrido",
                       "on-site", "presencial"):
            if current and not current["location"]:
                current["location"] = segment
            continue
        if (lowered in JOB_CHROME or lowered.startswith("filter by ")
                or lowered.startswith("location ")) and lowered not in (
                "easy apply", "candidatura simplificada", "applied",
                "candidatura realizada"):
            if current and current["company"]:
                flush()
            continue
        if len(segment) > 160 or JOB_RESULTS_COUNT.search(segment) \
                or lowered.startswith("dismiss "):
            continue
        if lowered in ("easy apply", "candidatura simplificada"):
            if current:
                current["easy_apply"] = True
            continue
        if lowered in ("applied", "candidatura realizada"):
            if current:
                current["applied"] = True
            continue
        if JOB_POSTED.match(segment):
            if current and not current["posted"]:
                current["posted"] = segment
            continue
        if current is None:
            current = start(segment)
            continue
        if not current["company"] and not _job_is_location(segment):
            current["company"] = segment
            continue
        if not current["location"] and _job_is_location(segment):
            current["location"] = segment
            continue
        if current["company"]:
            flush()
            current = start(segment)
            continue
        current["company"] = segment
    flush()
    deduped = []
    seen = set()
    for card in cards:
        key = (card["title"].lower(), card["company"].lower())
        if key not in seen:
            seen.add(key)
            deduped.append(card)
    return deduped


def match_job(title, terms):
    if isinstance(title, dict):
        text = " ".join(str(title.get(field) or "") for field in
                        ("title", "company", "location")).lower()
    else:
        text = str(title or "").lower()
    matched = []
    for term in terms or []:
        clean = str(term or "").strip().lower()
        if not clean:
            continue
        if " " in clean:
            found = clean in text
        else:
            found = bool(re.search(
                r"(?<![a-z0-9])" + re.escape(clean) + r"(?![a-z0-9])",
                text))
        if found and clean not in matched:
            matched.append(clean)
    total = len([term for term in terms or [] if str(term).strip()])
    return {"score": len(matched), "matched_terms": matched,
            "ratio": round(len(matched) / total, 3) if total else 0.0}


class _JobFailure(Exception):
    def __init__(self, error, ring, stop=None):
        super().__init__(error)
        self.error = _cap_str(error, 500)
        self.ring = ring
        self.stop = stop


def _job_selector_text(text):
    return str(text or "").replace("'", "").strip()[:80]


JOB_SELECTOR = re.compile(
    r"//(?P<role>[a-z*]+)(?:\[name(?P<op>\*?=)'(?P<name>[^']*)'\])?$")
JOB_RAW_ROLE = {value: key for key, value in DESKTOP_ROLE_MAP.items()}


def _job_desktop_fn(runner=None):
    run = runner or _run_desktop_ps
    state = {"nodes": None, "error": "", "hwnd": None,
             "wakes": 0, "last_wake": 0.0}

    def snapshot(fresh=False):
        if state["nodes"] is None or fresh:
            nodes = []
            for attempt in range(4):
                result = run("snapshot", json.dumps(
                    {"window": "LinkedIn - Brave"}))
                nodes = []
                if isinstance(result, dict):
                    for raw in _as_list(result.get("nodes")):
                        if isinstance(raw, dict):
                            stats = {"nodes": 0}
                            node = _normalize_desktop_node(
                                dict(raw, children=[]), stats)
                            if node:
                                nodes.append(node)
                if nodes:
                    state["error"] = ""
                    if isinstance(result, dict):
                        state["hwnd"] = result.get("hwnd")
                    if len(nodes) < 60 and state["hwnd"] \
                            and state["wakes"] < 8 \
                            and time.monotonic() - state["last_wake"] > 15:
                        state["wakes"] += 1
                        state["last_wake"] = time.monotonic()
                        woke = run("wake", json.dumps(
                            {"hwnd": state["hwnd"]}))
                        if isinstance(woke, dict) and woke.get("woke"):
                            state["error"] = (
                                f"surface woke nodes={woke.get('nodes')} "
                                f"elapsed_ms={woke.get('elapsed_ms')}")
                            continue
                    break
                state["error"] = _cap_str(
                    (result or {}).get("error")
                    or f"snapshot empty window={(result or {}).get('window')}",
                    300) if isinstance(result, dict) else "no result"
                time.sleep(1.0)
            state["nodes"] = nodes
        return state["nodes"]

    def parse(selector):
        tail = str(selector or "").rsplit("//", 1)[-1]
        match = JOB_SELECTOR.match("//" + tail)
        if not match:
            return "*", None, "="
        return (match.group("role"), match.group("name"),
                match.group("op") or "=")

    def matches(selector, fresh=False):
        role, name, op = parse(selector)
        found = []
        for node in snapshot(fresh=fresh):
            if role != "*" and node.get("role") != role:
                continue
            node_name = str(node.get("name") or "")
            if name is not None:
                if op == "*=" and name.lower() not in node_name.lower():
                    continue
                if op == "=" and node_name != name:
                    continue
            found.append(node)
        found.sort(key=lambda node: (
            node.get("rawType") not in ("edit", "combobox"),
            not node.get("enabled"), bool(node.get("offscreen"))))
        return found

    def desktop_fn(mode, text, value=None, fresh=False):
        if mode == "enter":
            state["nodes"] = None
            return run("press_enter", "")
        if mode == "find":
            found = matches(text, fresh=fresh)
            return {"ok": bool(found) or not state["error"],
                    "error": state["error"] if not found else "",
                    "found": [_public_desktop_node(node)
                              for node in found[:1000]],
                    "total": len(found), "ambiguous": len(found) > 1}
        found = matches(text)
        if not found:
            return {"ok": False, "acted": None, "set": None,
                    "error": "no match to act on"}
        target = found[0]
        request = {"window": "LinkedIn - Brave",
                   "name": target.get("name") or "",
                   "role": target.get("rawType") or ""}
        click_names = ("All filters", "Todos os filtros")
        keep_snapshot = False
        if mode == "set":
            request["value"] = "" if value is None else str(value)
            result = run("set_name", json.dumps(request))
        elif mode == "click" or (target.get("name") or "") in click_names:
            result = run("click_name", json.dumps(request))
            keep_snapshot = (target.get("name") or "") not in (
                "All filters", "Todos os filtros", "Show results",
                "Exibir resultados")
        else:
            result = run("act_name", json.dumps(request))
            keep_snapshot = (target.get("name") or "") in (
                "Remote", "Hybrid", "On-site", "Senior", "Entry-level",
                "Manager", "Director", "Executive", "Full-time",
                "Part-time", "Contract", "Internship", "Volunteer",
                "Past month", "Past week", "Past 24 hours", "Easy Apply",
                "Under 10 applicants", "In my network", "Verified",
                "Reset", "Show results", "Exibir resultados")
        if not keep_snapshot:
            state["nodes"] = None
        if not isinstance(result, dict):
            return {"ok": False, "error": "operator returned no result"}
        result = dict(result)
        result["acted"] = _public_desktop_node(target) \
            if result.get("acted") else None
        if mode == "set":
            result["set"] = _public_desktop_node(target) \
                if result.get("set") else None
            result["name"] = target.get("name")
        result["ambiguous"] = len(found) > 1
        return result

    desktop_fn.surface_wakes = lambda: state["wakes"]
    return desktop_fn


def _database_normalized(value):
    return re.sub(r"\s+", " ", str(value or "").strip().lower())


def _database_literal(value, limit=1000):
    if value is None:
        return "NULL"
    text = str(value).replace("\x00", "")[:limit]
    return "'" + text.replace("'", "''") + "'"


def _database_timestamp(value):
    text = str(value or "")
    if re.match(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}", text):
        return ("TO_TIMESTAMP_TZ("
                + _database_literal(text[:19], 32)
                + ", 'YYYY-MM-DD\"T\"HH24:MI:SS')")
    return "SYSTIMESTAMP"


def _database_run(sql, timeout=10.0):
    import shutil
    import subprocess
    if os.environ.get("DATABASE_DISABLED") == "1":
        return {"ok": False, "error": "database disabled"}
    client = os.environ.get("DATABASE_CLIENT") or shutil.which(
        "sqlplus")
    if not client:
        return {"ok": False, "error": "database client not found"}
    service = os.environ.get("DATABASE_SERVICE", "")
    if not re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", service):
        return {"ok": False, "error": "invalid database service"}
    script = (
        "WHENEVER SQLERROR EXIT SQL.SQLCODE\n"
        "SET DEFINE OFF\n"
        "SET ECHO OFF FEEDBACK OFF HEADING OFF PAGESIZE 0 "
        "LINESIZE 32767 LONG 1000000 LONGCHUNKSIZE 32767 TRIMSPOOL ON\n"
        + sql.strip() + "\nEXIT\n")
    started = time.monotonic()
    try:
        result = subprocess.run(
            [client, "-s", "-L", f"/@{service}"],
            input=script, capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 500),
                "elapsed_ms": int((time.monotonic() - started) * 1000)}
    output = (result.stdout or "").strip()
    elapsed = int((time.monotonic() - started) * 1000)
    if result.returncode != 0:
        return {"ok": False,
                "error": _cap_str(output or result.stderr or
                                  "database call failed", 500),
                "elapsed_ms": elapsed}
    return {"ok": True, "output": output, "elapsed_ms": elapsed}


def validate_database_boot(payload):
    if not isinstance(payload, dict):
        raise ValueError("database boot payload must be an object")
    timeout_s = payload.get("timeout_s", 240)
    if (not isinstance(timeout_s, int) or isinstance(timeout_s, bool)
            or not 10 <= timeout_s <= 240):
        raise ValueError("database boot timeout_s must be an integer 10-240")
    return {"timeout_s": timeout_s}


def _database_configured():
    if os.environ.get("DATABASE_DISABLED") == "1":
        return False
    return bool(re.fullmatch(r"[A-Za-z0-9_.-]{1,64}",
                             os.environ.get("DATABASE_SERVICE", "")))


def _database_ready(timeout=6.0):
    result = _database_run(
        "SELECT 'DATABASE_READY' FROM dual;", timeout=timeout)
    return bool(result.get("ok")
                and "DATABASE_READY" in result.get("output", ""))


def _database_service_name(env_name):
    value = os.environ.get(env_name, "")
    if re.fullmatch(r"[A-Za-z0-9_.-]{1,80}", value):
        return value
    return None


def _database_service_state(name):
    if not name or os.name != "nt":
        return None
    import subprocess
    try:
        result = subprocess.run(
            ["sc.exe", "query", name], capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return None
    match = re.search(r"STATE\s+:\s+\d+\s+(\w+)", result.stdout or "")
    return match.group(1).lower() if match else None


def _database_service_start(name):
    import subprocess
    try:
        result = subprocess.run(
            ["sc.exe", "start", name], capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=60)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 300)}
    output = ((result.stdout or "") + (result.stderr or "")).strip()
    if result.returncode == 0 or "1056" in output:
        return {"ok": True}
    return {"ok": False, "error": _cap_str(output or "service start failed",
                                            300)}


def _database_sysdba_startup():
    import shutil
    import subprocess
    client = os.environ.get("DATABASE_CLIENT") or shutil.which(
        "sqlplus")
    if not client:
        return {"ok": False, "error": "database client not found"}
    script = ("WHENEVER SQLERROR CONTINUE\n"
              "STARTUP\n"
              "ALTER PLUGGABLE DATABASE ALL OPEN;\n"
              "EXIT\n")
    try:
        result = subprocess.run(
            [client, "-s", "-L", "/ as sysdba"], input=script,
            capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=150)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 300)}
    output = ((result.stdout or "") + (result.stderr or "")).strip()
    if "ORA-" in output and "ORA-01081" not in output \
            and "ORA-01109" not in output:
        return {"ok": False, "error": _cap_str(output, 300)}
    return {"ok": True}


def _database_services():
    return {
        "listener": _database_service_name(
            "DATABASE_LISTENER_SERVICE"),
        "instance": _database_service_name(
            "DATABASE_INSTANCE_SERVICE"),
    }


def database_status():
    started = time.monotonic()
    if os.environ.get("DATABASE_DISABLED") == "1":
        return {"ok": True, "state": "disabled", "elapsed_ms": 0}
    if not _database_configured():
        return {"ok": True, "state": "unconfigured", "elapsed_ms": 0}
    ready = _database_ready()
    services = {kind: _database_service_state(name)
                for kind, name in _database_services().items()}
    schema = {"tables_expected": 0, "tables_present": 0, "missing": []}
    if ready:
        _script, tables = _database_schema_statements()
        present = _database_tables_present(tables) or []
        schema = {"tables_expected": len(tables),
                  "tables_present": len(present),
                  "missing": [name for name in tables
                              if name not in present]}
    return {"ok": True, "state": "ready" if ready else "absent",
            "services": services, "schema": schema,
            "elapsed_ms": int((time.monotonic() - started) * 1000)}


def database_start(timeout_s=240):
    started = time.monotonic()

    def elapsed():
        return int((time.monotonic() - started) * 1000)

    if os.environ.get("DATABASE_DISABLED") == "1":
        return {"ok": False, "state": "disabled",
                "error": "database disabled", "elapsed_ms": elapsed()}
    if not _database_configured():
        return {"ok": False, "state": "unconfigured",
                "error": "database service not configured",
                "elapsed_ms": elapsed()}
    if _database_ready():
        schema = _database_ensure_schema()
        if not schema.get("ok"):
            return {"ok": False, "state": "schema_failed",
                    "already_running": True, "started": [],
                    "schema": schema,
                    "error": schema.get("error", "schema incomplete"),
                    "elapsed_ms": elapsed()}
        return {"ok": True, "state": "ready", "already_running": True,
                "started": [], "schema": schema,
                "elapsed_ms": elapsed()}
    started_services = []
    errors = []
    for kind in ("listener", "instance"):
        name = _database_services()[kind]
        if not name:
            continue
        if _database_service_state(name) == "running":
            continue
        result = _database_service_start(name)
        if result.get("ok"):
            started_services.append(kind)
        else:
            errors.append(kind + ": " + str(result.get("error", "")))
    deadline = started + timeout_s
    sysdba_tried = False
    while time.monotonic() < deadline:
        if _database_ready():
            schema = _database_ensure_schema()
            if not schema.get("ok"):
                return {"ok": False, "state": "schema_failed",
                        "already_running": False,
                        "started": started_services, "schema": schema,
                        "error": schema.get("error",
                                            "schema incomplete"),
                        "elapsed_ms": elapsed()}
            return {"ok": True, "state": "ready",
                    "already_running": False,
                    "started": started_services, "schema": schema,
                    "elapsed_ms": elapsed()}
        if (not sysdba_tried
                and time.monotonic() - started > 90):
            sysdba_tried = True
            result = _database_sysdba_startup()
            if result.get("ok"):
                started_services.append("instance_open")
            else:
                errors.append("instance_open: "
                              + str(result.get("error", "")))
        time.sleep(2)
    return {"ok": False, "state": "failed", "started": started_services,
            "error": _cap_str("; ".join(errors)
                              or "database not ready before timeout", 500),
            "elapsed_ms": elapsed()}


DATABASE_SCHEMA_FILES = ("career_schema.sql", "security_kpi_schema.sql",
                         "dwb_scan_schema.sql", "course_index_schema.sql")


def _database_schema_dir():
    configured = os.environ.get("DATABASE_SCHEMA_DIR", "")
    candidates = [configured] if configured else []
    here = pathlib.Path(__file__).resolve()
    candidates.append(str(here.parent.parent / "database"))
    candidates.append(str(here.parent.parent.parent / "tools" / "database"))
    for candidate in candidates:
        if candidate and os.path.isdir(candidate):
            return candidate
    return None


def _database_schema_statements():
    directory = _database_schema_dir()
    if not directory:
        return None, []
    statements = []
    tables = []
    for name in DATABASE_SCHEMA_FILES:
        path = os.path.join(directory, name)
        if not os.path.isfile(path):
            return None, []
        text = pathlib.Path(path).read_text(encoding="utf-8")
        tables.extend(re.findall(
            r"(?im)^CREATE TABLE\s+(\w+)\s*\(", text))
        text = re.sub(r"(?im)^CREATE TABLE\s+",
                      "CREATE TABLE IF NOT EXISTS ", text)
        text = re.sub(r"(?im)^CREATE UNIQUE INDEX\s+",
                      "CREATE UNIQUE INDEX IF NOT EXISTS ", text)
        text = re.sub(r"(?im)^CREATE INDEX\s+",
                      "CREATE INDEX IF NOT EXISTS ", text)
        statements.append(text.strip())
    return "\n".join(statements), sorted(set(tables))


def _database_tables_present(tables):
    if not tables:
        return []
    names = ",".join(_database_literal(name.upper(), 64)
                     for name in tables)
    result = _database_run(
        "SELECT table_name FROM user_tables "
        f"WHERE table_name IN ({names});", timeout=15)
    if not result.get("ok"):
        return None
    found = {line.strip().lower()
             for line in result.get("output", "").splitlines()
             if line.strip()}
    return [name for name in tables if name.lower() in found]


def _database_ensure_schema():
    started = time.monotonic()
    script, tables = _database_schema_statements()
    if script is None:
        return {"ok": False, "error": "database schema files not found",
                "tables_expected": 0, "tables_present": 0, "missing": []}
    present_before = _database_tables_present(tables)
    indexes = sorted(set(re.findall(
        r"(?im)^CREATE (?:UNIQUE )?INDEX(?: IF NOT EXISTS)?\s+(\w+)",
        script)))
    if present_before is not None and len(present_before) == len(tables):
        names = ",".join(_database_literal(name.upper(), 64)
                         for name in indexes)
        probe = _database_run(
            "SELECT COUNT(*) FROM user_indexes "
            f"WHERE index_name IN ({names});", timeout=15)
        found = re.search(r"(\d+)", probe.get("output", "")) \
            if probe.get("ok") else None
        if found and int(found.group(1)) >= len(indexes):
            return {"ok": True, "tables_expected": len(tables),
                    "tables_present": len(tables), "missing": [],
                    "created": [], "indexes_expected": len(indexes),
                    "elapsed_ms": int((time.monotonic() - started)
                                      * 1000)}
    result = _database_run(script, timeout=90)
    if not result.get("ok"):
        return {"ok": False,
                "error": _cap_str(result.get("error", "schema failed"),
                                  500),
                "tables_expected": len(tables),
                "tables_present": len(present_before or []),
                "missing": [name for name in tables
                            if name not in (present_before or [])]}
    present = _database_tables_present(tables)
    missing = [name for name in tables if name not in (present or [])]
    created = [name for name in (present or [])
               if name not in (present_before or [])]
    return {"ok": not missing, "tables_expected": len(tables),
            "tables_present": len(present or []), "missing": missing,
            "created": created,
            "elapsed_ms": int((time.monotonic() - started) * 1000)}


class _DatabaseTunnel:
    def __init__(self, maxsize=200):
        import queue
        import threading
        self.queue = queue.Queue(maxsize=maxsize)
        self.dropped = 0
        self.written = 0
        self.thread = threading.Thread(target=self._writer, daemon=True)
        self.thread.start()

    def record(self, command, ok, elapsed_ms):
        event = {"command": command, "ok": bool(ok),
                 "elapsed_ms": int(elapsed_ms)}
        try:
            self.queue.put_nowait(event)
        except Exception:
            self.dropped += 1

    def _writer(self):
        import queue as queue_module
        while True:
            try:
                first = self.queue.get(timeout=1)
            except queue_module.Empty:
                continue
            batch = [first]
            while len(batch) < 20:
                try:
                    batch.append(self.queue.get_nowait())
                except queue_module.Empty:
                    break
            try:
                self._write(batch)
            finally:
                for _ in batch:
                    self.queue.task_done()

    def _write(self, batch):
        rows = []
        for event in batch:
            level = "info" if event["ok"] else "error"
            context = json.dumps(event, separators=(",", ":"))
            rows.append(
                "INSERT INTO institute_log_event "
                "(surface, \"level\", event_type, message_sanitized, "
                "context_json) VALUES ('operator', "
                + _database_literal(level, 30)
                + ", 'catalog_action', "
                + _database_literal(event["command"], 80)
                + ", JSON(" + _database_literal(context, 1000) + "));")
        result = _database_run("\n".join(rows) + "\nCOMMIT;",
                               timeout=10)
        if result.get("ok"):
            self.written += len(batch)
        else:
            self.dropped += len(batch)

    def flush(self, timeout=2.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.queue.empty():
                return True
            time.sleep(0.05)
        return self.queue.empty()


_DATABASE_TUNNEL = None


def _database_tunnel():
    global _DATABASE_TUNNEL
    if _DATABASE_TUNNEL is None and _database_configured():
        _DATABASE_TUNNEL = _DatabaseTunnel()
    return _DATABASE_TUNNEL


def _database_profile_answers():
    result = _database_run("""
SELECT COALESCE(JSON_ARRAYAGG(
  JSON_OBJECT(
    'profile_answer_id' VALUE p.profile_answer_id,
    'question_text' VALUE q.question_text,
    'question_normalized' VALUE q.question_normalized,
    'question_type' VALUE p.question_type,
    'skill' VALUE p.skill,
    'answer_text' VALUE p.answer_text,
    'basis' VALUE p.basis
    RETURNING CLOB)
  RETURNING CLOB), TO_CLOB('[]'))
FROM profile_answer p
LEFT JOIN application_question q
  ON q.application_question_id = p.application_question_id
WHERE p.valid_to IS NULL
  AND p.valid_from <= SYSTIMESTAMP;
""")
    if not result.get("ok"):
        return result
    try:
        answers = json.loads(result.get("output") or "[]")
    except ValueError as exc:
        return {"ok": False, "error": f"database answer parse: {exc}",
                "elapsed_ms": result.get("elapsed_ms")}
    return {"ok": True, "answers": answers if isinstance(answers, list)
            else [], "elapsed_ms": result.get("elapsed_ms")}


def _database_application_sql(record):
    title = _database_literal(record.get("title"), 300)
    title_norm = _database_literal(
        _database_normalized(record.get("title")), 300)
    company = _database_literal(record.get("company"), 300)
    company_norm = _database_literal(
        _database_normalized(record.get("company")), 300)
    location = _database_literal(record.get("location"), 300)
    status = _database_literal(record.get("status") or "skipped", 60)
    resume = _database_literal(record.get("resume_used"), 300)
    verified = 1 if record.get("verified") else 0
    attempts = int(record.get("attempts") or 0)
    submitted = (_database_timestamp(record.get("submitted_at"))
                 if record.get("submitted_at") else "NULL")
    lines = [
        "DECLARE",
        "  v_posting NUMBER;",
        "  v_application NUMBER;",
        "  v_question NUMBER;",
        "  v_profile NUMBER;",
        "BEGIN",
        "  MERGE INTO job_posting p USING (SELECT 1 AS one FROM dual) s",
        f"    ON (p.company_normalized = {company_norm}",
        f"        AND p.title_normalized = {title_norm}",
        f"        AND NVL(p.location, '') = NVL({location}, ''))",
        "  WHEN MATCHED THEN UPDATE SET",
        f"    p.title = {title}, p.company = {company},",
        "    p.last_seen_at = SYSTIMESTAMP",
        "  WHEN NOT MATCHED THEN INSERT",
        "    (title, title_normalized, company, company_normalized,",
        "     location)",
        f"    VALUES ({title}, {title_norm}, {company}, "
        f"{company_norm}, {location});",
        "  SELECT job_posting_id INTO v_posting FROM job_posting",
        f"   WHERE company_normalized = {company_norm}",
        f"     AND title_normalized = {title_norm}",
        f"     AND NVL(location, '') = NVL({location}, '');",
        "  MERGE INTO job_application a USING (SELECT 1 AS one FROM dual) s",
        "    ON (a.job_posting_id = v_posting)",
        "  WHEN MATCHED THEN UPDATE SET",
        f"    a.status = {status}, a.resume_used = {resume},",
        f"    a.verified = {verified}, a.attempts = {attempts},",
        f"    a.submitted_at = {submitted},",
        "    a.updated_at = SYSTIMESTAMP",
        "  WHEN NOT MATCHED THEN INSERT",
        "    (job_posting_id, status, resume_used, verified, attempts,",
        "     submitted_at)",
        f"    VALUES (v_posting, {status}, {resume}, {verified}, "
        f"{attempts}, {submitted});",
        "  SELECT job_application_id INTO v_application",
        "    FROM job_application WHERE job_posting_id = v_posting;",
        "  DELETE FROM application_stage_event",
        "   WHERE job_application_id = v_application;",
    ]
    for stage in record.get("stages") or []:
        if not isinstance(stage, dict):
            continue
        controls = json.dumps(stage.get("controls") or [],
                              ensure_ascii=False)
        lines.extend([
            "  INSERT INTO application_stage_event",
            "    (job_application_id, stage, stage_total, label, status,",
            "     controls_json, occurred_at)",
            f"  VALUES (v_application, {int(stage.get('stage') or 0)}, "
            f"{int(stage.get('stage_total') or 0)}, "
            f"{_database_literal(stage.get('label'), 200)}, "
            f"{_database_literal(stage.get('status') or 'in_progress', 60)}, "
            f"JSON({_database_literal(controls, 4000)}), "
            f"{_database_timestamp(stage.get('at'))});",
        ])
    for detail in record.get("answers_detail") or []:
        if not isinstance(detail, dict):
            continue
        question = _database_literal(detail.get("question"), 500)
        question_norm = _database_literal(
            _database_normalized(detail.get("question")), 500)
        question_type = _database_literal(
            detail.get("question_type") or "question", 60)
        skill = _database_literal(detail.get("skill"), 80)
        answer = _database_literal(detail.get("answer"), 500)
        basis = _database_literal(detail.get("basis"), 1000)
        lines.extend([
            "  MERGE INTO application_question q",
            "    USING (SELECT 1 AS one FROM dual) s",
            f"    ON (q.question_normalized = {question_norm})",
            "  WHEN MATCHED THEN UPDATE SET",
            f"    q.question_text = {question},",
            f"    q.question_type = {question_type}, q.skill = {skill}",
            "  WHEN NOT MATCHED THEN INSERT",
            "    (question_text, question_normalized, question_type, skill)",
            f"    VALUES ({question}, {question_norm}, "
            f"{question_type}, {skill});",
            "  SELECT application_question_id INTO v_question",
            "    FROM application_question",
            f"   WHERE question_normalized = {question_norm};",
            "  v_profile := NULL;",
            "  SELECT MAX(profile_answer_id) INTO v_profile",
            "    FROM profile_answer",
            "   WHERE valid_to IS NULL",
            f"     AND question_type = {question_type}",
            f"     AND NVL(skill, '') = NVL({skill}, '');",
            "  MERGE INTO application_answer a",
            "    USING (SELECT 1 AS one FROM dual) s",
            "    ON (a.job_application_id = v_application",
            "        AND a.application_question_id = v_question)",
            "  WHEN MATCHED THEN UPDATE SET",
            "    a.profile_answer_id = v_profile,",
            f"    a.answer_text = {answer}, a.basis = {basis},",
            "    a.answered_at = SYSTIMESTAMP",
            "  WHEN NOT MATCHED THEN INSERT",
            "    (job_application_id, application_question_id,",
            "     profile_answer_id, answer_text, basis, answered_at)",
            f"    VALUES (v_application, v_question, v_profile, "
            f"{answer}, {basis}, SYSTIMESTAMP);",
        ])
    lines.extend([
        "  COMMIT;",
        "END;",
        "/",
        "SELECT 'DATABASE_OK' FROM dual;",
    ])
    return "\n".join(lines)


def _database_tracker_sql(counts):
    return (
        "INSERT INTO tracker_snapshot "
        "(saved_count, in_progress_count, applied_count, interview_count) "
        f"VALUES ({int(counts.get('saved') or 0)}, "
        f"{int(counts.get('in_progress') or 0)}, "
        f"{int(counts.get('applied') or 0)}, "
        f"{int(counts.get('interview') or 0)});\n"
        "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")


NAVIGATION_SENSITIVE_QUERY = {
    "access_token", "auth", "authorization", "code", "cookie",
    "key", "otp", "password", "passwd", "secret", "session",
    "sig", "signature", "token",
}
NAVIGATION_SLA_MS = {
    "career": 15000,
    "bhv_telegram": 10000,
    "mission_control": 5000,
    "dwb_monitoring": 10000,
    "whatsapp": 10000,
    "browser": 15000,
}


def sanitize_navigation_url(url):
    from urllib.parse import parse_qsl, urlencode, urlsplit, urlunsplit
    text = str(url or "").strip()
    if not text:
        return None
    if "://" not in text:
        text = "https://" + text
    try:
        parts = urlsplit(text)
    except ValueError:
        return None
    if parts.scheme not in ("http", "https") or not parts.hostname:
        return None
    host = parts.hostname.lower()
    if parts.port:
        host = f"{host}:{parts.port}"
    query = []
    for key, value in parse_qsl(parts.query, keep_blank_values=True):
        lowered = key.lower()
        if lowered in NAVIGATION_SENSITIVE_QUERY or any(
                marker in lowered for marker in
                ("token", "password", "secret", "session", "cookie")):
            query.append((key, "[removed]"))
        else:
            query.append((key, value[:100]))
    path = re.sub(r"/[A-Za-z0-9_-]{32,}(?=/|$)", "/[id]",
                  parts.path or "/")
    return urlunsplit((parts.scheme, host, path,
                       urlencode(query), ""))


def classify_navigation_url(url, surface="browser"):
    from urllib.parse import parse_qsl, urlsplit
    clean = sanitize_navigation_url(url)
    if not clean:
        return None
    parts = urlsplit(clean)
    host = parts.hostname or ""
    path = parts.path or "/"
    lowered = f"{host}{path}".lower()
    query = dict(parse_qsl(parts.query, keep_blank_values=True))
    if surface == "career" or "/jobs" in lowered:
        category = "job_search"
    elif surface in ("bhv_telegram", "whatsapp") or any(
            marker in lowered for marker in
            ("/messages", "/messaging", "/chat")):
        category = "messaging"
    elif surface == "mission_control":
        category = "mission_control"
    elif surface == "dwb_monitoring":
        category = "monitoring"
    elif any(marker in lowered for marker in
             ("/login", "/checkpoint", "/verify", "/auth")):
        category = "auth_checkpoint"
    else:
        category = "web_surface"
    signals = []
    score = 0
    if parts.scheme != "https":
        signals.append("plain_http")
        score += 25
    if re.fullmatch(r"\d{1,3}(?:\.\d{1,3}){3}", host):
        signals.append("ip_host")
        score += 20
    if "xn--" in host:
        signals.append("punycode_host")
        score += 15
    if host.count(".") >= 4:
        signals.append("deep_subdomain")
        score += 10
    for marker in ("wallet", "seed", "password", "verify-account",
                   "download", "update-now"):
        if marker in lowered:
            signals.append(f"path:{marker}")
            score += 15
    removed = sum(1 for value in query.values()
                  if value == "[removed]")
    if removed:
        signals.append("sensitive_query_removed")
        score += 5
    if category == "auth_checkpoint":
        signals.append("auth_checkpoint")
        score += 20
    score = min(score, 100)
    level = ("critical" if score >= 70 else
             "high" if score >= 45 else
             "medium" if score >= 20 else "low")
    return {
        "url_sanitized": clean,
        "host": host,
        "path": path,
        "query_keys": sorted(query),
        "category": category,
        "risk_score": score,
        "risk_level": level,
        "signals": signals,
    }


def navigation_sla_ms(surface, url):
    return NAVIGATION_SLA_MS.get(surface, 10000)


def predict_navigation(events, current_url):
    current = sanitize_navigation_url(current_url)
    transitions = {}
    durations = []
    breaches = 0
    total = 0
    previous = None
    for event in events or []:
        if not isinstance(event, dict):
            continue
        url = sanitize_navigation_url(event.get("url_sanitized")
                                      or event.get("url"))
        if not url:
            continue
        if previous == current:
            item = transitions.setdefault(
                url, {"url": url, "count": 0, "durations": [],
                      "breaches": 0})
            item["count"] += 1
            duration = event.get("duration_ms")
            if isinstance(duration, (int, float)):
                item["durations"].append(duration)
                durations.append(duration)
            sla = event.get("sla_ms") or navigation_sla_ms(
                event.get("surface"), url)
            if isinstance(duration, (int, float)) and duration > sla:
                item["breaches"] += 1
                breaches += 1
            total += 1
        previous = url
    ranked = sorted(transitions.values(),
                    key=lambda item: (-item["count"], item["url"]))
    for item in ranked:
        values = sorted(item.pop("durations"))
        item["expected_duration_ms"] = (
            values[len(values) // 2] if values else None)
        item["sla_breach_rate"] = (
            (item["breaches"] + 1) / (item["count"] + 2))
    durations.sort()
    return {
        "current_url": current,
        "sample_size": total,
        "next": ranked[:5],
        "expected_duration_ms": (
            durations[len(durations) // 2] if durations else None),
        "sla_breach_rate": (breaches + 1) / (total + 2),
        "basis": "transition history" if total else "cold start",
    }


def _database_navigation_sql(event):
    surface = str(event.get("surface") or "browser")[:60]
    identified = classify_navigation_url(event.get("url"), surface)
    if not identified:
        return None
    url = identified["url_sanitized"]
    duration = int(event.get("duration_ms") or 0)
    sla = int(event.get("sla_ms")
              or navigation_sla_ms(surface, url))
    url_hash = hashlib.sha256(url.encode("utf-8")).hexdigest()
    signals = json.dumps(identified["signals"], ensure_ascii=False)
    alert = ""
    if identified["risk_score"] >= 45 or duration > sla:
        severity = identified["risk_level"] if duration <= sla else "high"
        message = (
            f"{identified['category']} risk {identified['risk_score']} "
            f"duration {duration}ms sla {sla}ms")
        alert = (
            "  INSERT INTO dwb_alert "
            "(navigation_event_id, severity, category, message) VALUES ("
            f"v_event, {_database_literal(severity, 30)}, "
            f"{_database_literal(identified['category'], 60)}, "
            f"{_database_literal(message, 500)});\n")
    return (
        "DECLARE\n  v_event NUMBER;\nBEGIN\n"
        "  INSERT INTO navigation_event "
        "(surface, url_sanitized, url_hash, host, path, category, "
        "risk_score, risk_level, signals_json, duration_ms, sla_ms, "
        "sla_met, status, source) VALUES ("
        f"{_database_literal(surface, 60)}, "
        f"{_database_literal(url, 1000)}, "
        f"{_database_literal(url_hash, 64)}, "
        f"{_database_literal(identified['host'], 255)}, "
        f"{_database_literal(identified['path'], 1000)}, "
        f"{_database_literal(identified['category'], 60)}, "
        f"{identified['risk_score']}, "
        f"{_database_literal(identified['risk_level'], 30)}, "
        f"JSON({_database_literal(signals, 1000)}), "
        f"{duration}, {sla}, {1 if duration <= sla else 0}, "
        f"{_database_literal(event.get('status') or 'observed', 60)}, "
        f"{_database_literal(event.get('source') or 'operator', 60)})"
        " RETURNING navigation_event_id INTO v_event;\n"
        + alert +
        "  COMMIT;\nEND;\n/\n"
        "SELECT 'DATABASE_OK' FROM dual;")


DWB_SCAN_CATEGORIES = {
    "cookies", "passwords", "autofill", "information", "domain_detect",
    "google_accounts", "notice", "history", "logins", "other_log",
}
DWB_SCAN_SEVERITIES = {"critical", "high", "medium", "low"}
DWB_SCAN_SLAS = {"15 min", "1 h", "4 h", "24 h"}
DWB_SCAN_ACTIONS = {"revoke session", "force reset", "notify owner", "record"}
DWB_SCAN_STATES = {
    "observed", "validated", "correlated", "notified",
    "revocation_requested", "revoked", "swept", "eradicated",
    "monitored_for_recurrence",
}
DWB_SCAN_STATUSES = {"PENDING_REVOCATION", "REVOKED", "CLOSED"}


def _dwb_count(payload, name, high=2000000000):
    value = payload.get(name, 0)
    if not isinstance(value, int) or isinstance(value, bool) \
            or not 0 <= value <= high:
        raise ValueError(f"dwb_scan_history {name} must be an integer 0-{high}")
    return value


def _dwb_hash(payload, name, required=False):
    value = payload.get(name)
    if value is None and not required:
        return None
    if not isinstance(value, str) or not re.fullmatch(r"[a-f0-9]{64}", value):
        raise ValueError(f"dwb_scan_history {name} must be a sha256 hex hash")
    return value


def _dwb_timestamp(payload, name):
    value = payload.get(name)
    if value is None:
        return None
    if not isinstance(value, str) or not re.match(
            r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}", value):
        raise ValueError(f"dwb_scan_history {name} must be an ISO timestamp")
    return value[:32]


def _dwb_detection_rows(payload, full):
    rows = payload.get("detections")
    if not isinstance(rows, list) or len(rows) > 32:
        raise ValueError("dwb_scan_history detections must be a list of at most 32")
    cleaned = []
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("dwb_scan_history detection must be an object")
        category = row.get("category")
        if category not in DWB_SCAN_CATEGORIES:
            raise ValueError("dwb_scan_history category not allowed")
        state = row.get("state", "observed")
        status = row.get("status", "PENDING_REVOCATION")
        if state not in DWB_SCAN_STATES or status not in DWB_SCAN_STATUSES:
            raise ValueError("dwb_scan_history state/status not allowed")
        item = {"category": category, "state": state, "status": status,
                "acknowledged_at": _dwb_timestamp(row, "acknowledged_at")}
        if full:
            if row.get("severity") not in DWB_SCAN_SEVERITIES \
                    or row.get("sla") not in DWB_SCAN_SLAS \
                    or row.get("action") not in DWB_SCAN_ACTIONS:
                raise ValueError("dwb_scan_history severity/sla/action not allowed")
            item.update({
                "severity": row["severity"], "sla": row["sla"],
                "action": row["action"],
                "files_count": _dwb_count(row, "files_count", 10000000),
                "lines_count": _dwb_count(row, "lines_count"),
                "detected_at": _dwb_timestamp(row, "detected_at"),
            })
        cleaned.append(item)
    return cleaned


def validate_dwb_scan_history(payload):
    if not isinstance(payload, dict):
        raise ValueError("dwb_scan_history payload must be an object")
    kind = payload.get("kind")
    if kind not in ("scan", "report", "detection_state"):
        raise ValueError("dwb_scan_history kind not allowed")
    scan_ref = payload.get("scan_ref")
    if not isinstance(scan_ref, str) \
            or not re.fullmatch(r"[a-f0-9]{16,64}", scan_ref):
        raise ValueError("dwb_scan_history scan_ref must be hex")
    cleaned = {"kind": kind, "scan_ref": scan_ref}
    if kind == "report":
        if payload.get("report_kind") not in ("html", "pdf", "json") \
                or payload.get("gate_result", "approved") not in (
                    "approved", "denied"):
            raise ValueError("dwb_scan_history report_kind/gate_result not allowed")
        cleaned.update({
            "report_kind": payload["report_kind"],
            "gate_result": payload.get("gate_result", "approved"),
            "rows_count": _dwb_count(payload, "rows_count", 10000000),
        })
        return cleaned
    if kind == "detection_state":
        cleaned["detections"] = _dwb_detection_rows(payload, full=False)
        return cleaned
    for name in ("complete", "verified"):
        if not isinstance(payload.get(name, False), bool):
            raise ValueError(f"dwb_scan_history {name} must be a boolean")
    host_tag = payload.get("host_tag")
    if host_tag is not None and (not isinstance(host_tag, str)
                                 or not re.fullmatch(r"[A-Za-z0-9_-]{1,30}",
                                                     host_tag)):
        raise ValueError("dwb_scan_history host_tag not allowed")
    cleaned.update({
        "folder_hash": _dwb_hash(payload, "folder_hash", required=True),
        "scanned_at": _dwb_timestamp(payload, "scanned_at"),
        "duration_ms": _dwb_count(payload, "duration_ms", 3600000),
        "files_collected": _dwb_count(payload, "files_collected", 10000000),
        "total_lines": _dwb_count(payload, "total_lines"),
        "types_count": _dwb_count(payload, "types_count", 10000),
        "critical_types": _dwb_count(payload, "critical_types", 10000),
        "host_score": _dwb_count(payload, "host_score", 1000000),
        "host_tag": host_tag,
        "complete": payload.get("complete", False),
        "verified": payload.get("verified", False),
        "skipped_total": _dwb_count(payload, "skipped_total", 10000000),
        "duplicates_count": _dwb_count(payload, "duplicates_count", 10000000),
        "invalid_count": _dwb_count(payload, "invalid_count", 10000000),
        "evidence_sha256": _dwb_hash(payload, "evidence_sha256"),
        "detections": _dwb_detection_rows(payload, full=True),
    })
    return cleaned


def _database_dwb_scan_history_sql(payload):
    ref = _database_literal(payload["scan_ref"], 64)
    if payload["kind"] == "report":
        return (
            "INSERT INTO dwb_report "
            "(dwb_scan_id, scan_ref, report_kind, gate_result, rows_count) "
            "VALUES ((SELECT dwb_scan_id FROM dwb_scan "
            f"WHERE scan_ref = {ref}), {ref}, "
            f"{_database_literal(payload['report_kind'], 20)}, "
            f"{_database_literal(payload['gate_result'], 20)}, "
            f"{payload['rows_count']});\n"
            "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")
    if payload["kind"] == "detection_state":
        updates = "".join(
            "  UPDATE dwb_detection SET "
            f"state = {_database_literal(row['state'], 40)}, "
            f"status = {_database_literal(row['status'], 30)}, "
            "acknowledged_at = COALESCE("
            + (_database_timestamp(row["acknowledged_at"])
               if row.get("acknowledged_at") else "NULL")
            + ", acknowledged_at), updated_at = SYSTIMESTAMP "
            "WHERE dwb_scan_id = (SELECT dwb_scan_id FROM dwb_scan "
            f"WHERE scan_ref = {ref}) AND category = "
            f"{_database_literal(row['category'], 60)};\n"
            for row in payload["detections"])
        return ("BEGIN\n" + updates + "  COMMIT;\nEND;\n/\n"
                "SELECT 'DATABASE_OK' FROM dual;")
    detections = "".join(
        "    INSERT INTO dwb_detection "
        "(dwb_scan_id, category, severity, sla, action, state, status, "
        "files_count, lines_count, detected_at) VALUES (v_scan, "
        f"{_database_literal(row['category'], 60)}, "
        f"{_database_literal(row['severity'], 20)}, "
        f"{_database_literal(row['sla'], 30)}, "
        f"{_database_literal(row['action'], 60)}, "
        f"{_database_literal(row['state'], 40)}, "
        f"{_database_literal(row['status'], 30)}, "
        f"{row['files_count']}, {row['lines_count']}, "
        f"{_database_timestamp(row.get('detected_at'))});\n"
        for row in payload["detections"])
    return (
        "DECLARE\n  v_scan NUMBER;\n  v_exists NUMBER;\nBEGIN\n"
        f"  SELECT COUNT(*) INTO v_exists FROM dwb_scan WHERE scan_ref = {ref};\n"
        "  IF v_exists = 0 THEN\n"
        "    INSERT INTO dwb_scan "
        "(scan_ref, folder_hash, scanned_at, duration_ms, files_collected, "
        "total_lines, types_count, critical_types, host_score, host_tag, "
        "complete, verified, skipped_total, duplicates_count, invalid_count, "
        "evidence_sha256) VALUES ("
        f"{ref}, {_database_literal(payload['folder_hash'], 64)}, "
        f"{_database_timestamp(payload.get('scanned_at'))}, "
        f"{payload['duration_ms']}, {payload['files_collected']}, "
        f"{payload['total_lines']}, {payload['types_count']}, "
        f"{payload['critical_types']}, {payload['host_score']}, "
        f"{_database_literal(payload.get('host_tag'), 30)}, "
        f"{1 if payload['complete'] else 0}, "
        f"{1 if payload['verified'] else 0}, "
        f"{payload['skipped_total']}, {payload['duplicates_count']}, "
        f"{payload['invalid_count']}, "
        f"{_database_literal(payload.get('evidence_sha256'), 64)})"
        " RETURNING dwb_scan_id INTO v_scan;\n"
        + detections
        + "  END IF;\n  COMMIT;\nEND;\n/\n"
        "SELECT 'DATABASE_OK' FROM dual;")


SECURITY_KPI_EVENTS = {
    "grant_issued", "grant_expired", "screen_locked", "screen_unlocked",
    "session_paused", "session_resumed", "copy_denied",
    "export_gate_denied", "export_gate_approved", "admin_block",
}


def validate_security_kpi_event(payload):
    if not isinstance(payload, dict):
        raise ValueError("security_kpi_event payload must be an object")
    kind = payload.get("kind", "record")
    if kind not in ("record", "counts"):
        raise ValueError("security_kpi_event kind not allowed")
    if kind == "counts":
        return {"kind": "counts"}
    event_type = payload.get("event_type")
    if event_type not in SECURITY_KPI_EVENTS:
        raise ValueError("security_kpi_event event_type not allowed")
    member_ref_hash = payload.get("member_ref_hash")
    if member_ref_hash is not None and (
            not isinstance(member_ref_hash, str)
            or not re.fullmatch(r"[a-f0-9]{64}", member_ref_hash)):
        raise ValueError(
            "security_kpi_event member_ref_hash must be a sha256 hex hash")
    surface = payload.get("surface")
    if surface is not None and (
            not isinstance(surface, str)
            or not re.fullmatch(r"[a-z0-9_]{1,60}", surface)):
        raise ValueError("security_kpi_event surface not allowed")
    occurred_at = payload.get("occurred_at")
    if occurred_at is not None and (
            not isinstance(occurred_at, str)
            or not re.match(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}",
                            occurred_at)):
        raise ValueError(
            "security_kpi_event occurred_at must be an ISO timestamp")
    return {"kind": "record", "event_type": event_type,
            "member_ref_hash": member_ref_hash, "surface": surface,
            "occurred_at": occurred_at[:32] if occurred_at else None}


def _database_security_kpi_sql(payload):
    return (
        "INSERT INTO security_kpi_event "
        "(event_type, member_ref_hash, surface, occurred_at) VALUES ("
        f"{_database_literal(payload['event_type'], 60)}, "
        f"{_database_literal(payload.get('member_ref_hash'), 64)}, "
        f"{_database_literal(payload.get('surface'), 100)}, "
        f"{_database_timestamp(payload.get('occurred_at'))});\n"
        "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")


def _database_security_kpi_counts():
    result = _database_run("""
SELECT COALESCE(JSON_OBJECTAGG(event_type VALUE cnt RETURNING CLOB),
  TO_CLOB('{}'))
FROM (SELECT event_type, COUNT(*) AS cnt
      FROM security_kpi_event GROUP BY event_type);
""")
    if not result.get("ok"):
        return result
    try:
        counts = json.loads(result.get("output") or "{}")
    except ValueError as exc:
        return {"ok": False, "error": f"database kpi parse: {exc}",
                "elapsed_ms": result.get("elapsed_ms")}
    cleaned = {name: int(counts.get(name) or 0)
               for name in sorted(SECURITY_KPI_EVENTS)}
    return {"ok": True, "counts": cleaned,
            "elapsed_ms": result.get("elapsed_ms")}


def validate_log_event(payload):
    if not isinstance(payload, dict):
        raise ValueError("log_event payload must be an object")
    surface = payload.get("surface")
    if not isinstance(surface, str) or not re.fullmatch(
            r"[a-z0-9_]{1,60}", surface):
        raise ValueError("log_event surface not allowed")
    event_type = payload.get("event_type")
    if not isinstance(event_type, str) or not re.fullmatch(
            r"[a-z0-9_]{1,60}", event_type):
        raise ValueError("log_event event_type not allowed")
    cleaned = {"surface": surface, "event_type": event_type}
    for key in ("created", "changed", "removed"):
        value = payload.get(key) or []
        if not isinstance(value, list) or len(value) > 200 or not all(
                isinstance(item, str) and 1 <= len(item) <= 300
                and "\x00" not in item for item in value):
            raise ValueError(f"log_event {key} must be a path list")
        cleaned[key] = value
    watched = payload.get("watched")
    if watched is not None and (not isinstance(watched, int)
                                or isinstance(watched, bool)
                                or not 0 <= watched <= 100000):
        raise ValueError("log_event watched must be a count")
    cleaned["watched"] = watched
    return cleaned


def _database_log_event_sql(payload):
    context = json.dumps(
        {key: payload.get(key)
         for key in ("created", "changed", "removed", "watched")},
        separators=(",", ":"))
    message = (
        f"created={len(payload.get('created') or [])} "
        f"changed={len(payload.get('changed') or [])} "
        f"removed={len(payload.get('removed') or [])}")
    return (
        "INSERT INTO institute_log_event "
        "(surface, \"level\", event_type, message_sanitized, "
        "context_json) VALUES ("
        + _database_literal(payload["surface"], 60) + ", 'info', "
        + _database_literal(payload["event_type"], 60) + ", "
        + _database_literal(message, 80)
        + ", JSON(" + _database_literal(context, 1000) + "));\n"
        "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")


def _database_call(action, payload):
    if action == "profile_answers":
        return _database_profile_answers()
    if action == "record_application":
        result = _database_run(_database_application_sql(payload))
    elif action == "record_tracker":
        result = _database_run(_database_tracker_sql(payload))
    elif action == "record_dwb_scan_history":
        result = _database_run(_database_dwb_scan_history_sql(payload))
    elif action == "record_log_event":
        result = _database_run(_database_log_event_sql(payload))
    elif action == "record_security_kpi_event":
        result = _database_run(_database_security_kpi_sql(payload))
    elif action == "security_kpi_counts":
        return _database_security_kpi_counts()
    elif action == "record_navigation":
        sql = _database_navigation_sql(payload)
        if not sql:
            return {"ok": False, "error": "invalid navigation url"}
        result = _database_run(sql)
    else:
        return {"ok": False, "error": "unknown database action"}
    if result.get("ok") and "DATABASE_OK" not in result.get(
            "output", ""):
        return {"ok": False, "error": "database confirmation missing",
                "elapsed_ms": result.get("elapsed_ms")}
    return result


def job_search(payload, desktop_fn=None, emit_event=None, runner=None,
               cache_path=None, sleep=time.sleep, clock=time.monotonic,
               wait_timeout=45.0, poll_interval=0.5, launcher=None,
               max_attempts=JOB_MAX_ATTEMPTS, wall_clock=None,
               registry_path=None, database_fn=None):
    real_surface = desktop_fn is None
    if database_fn is None and real_surface and os.name == "nt" \
            and os.environ.get("DATABASE_DISABLED") != "1" \
            and os.environ.get("DATABASE_SERVICE"):
        database_fn = _database_call
    database = {"enabled": database_fn is not None,
                "profile_answers": 0, "recorded": 0,
                "tracker_recorded": False, "navigation_recorded": 0,
                "errors": []}
    navigation_seen = {"url": None, "at": None}
    if desktop_fn is None:
        desktop_fn = _job_desktop_fn(runner)
    if registry_path is None and real_surface:
        registry_path = _migrate_legacy_file(os.path.join(
            os.path.expanduser("~"), "Downloads",
            "job-applications.jsonl"))
    if emit_event is None:
        def emit_event(event):
            print(json.dumps(event, ensure_ascii=False), flush=True)
    if launcher is None:
        launcher = _launch_external_brave
    if wall_clock is None:
        def wall_clock():
            return time.strftime("%Y-%m-%dT%H:%M:%S%z")
    started = clock()
    rings = []
    jobs = []
    applications = []
    recoveries = []
    config = None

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

    last_read_error = {"error": ""}

    def read_names(roles=("button", "text", "checkbox"),
                   fresh_first=False):
        names = []
        last_read_error["error"] = ""
        for position, role in enumerate(roles):
            result = find(f"{JOB_SCOPE}//{role}",
                          fresh=fresh_first and position == 0)
            if result.get("error"):
                last_read_error["error"] = str(result["error"])
            for name in names_of(result):
                if name and name not in names:
                    names.append(name)
        for name in names:
            for match in re.findall(
                    r"(?:https?://|www\.)[^\s\"'<>]+", name):
                database_navigation(match)
        return names

    def act_selector(selector, label, ring, mode="act"):
        result = desktop_fn(mode, selector)
        invalidate_finds()
        if not isinstance(result, dict) or not result.get("ok"):
            error = (result or {}).get("error") or "act failed"
            raise _JobFailure(f"{label}: {error}", ring)
        return result

    def checked_of(result):
        for item in (result or {}).get("found") or []:
            if isinstance(item, dict) and item.get("checked") is not None:
                return bool(item["checked"])
        return None

    def try_act_first(selectors, label, ring, mode="act"):
        selector, result = first_selector(selectors)
        if not selector:
            return None
        act_selector(selector, label, ring, mode=mode)
        return result

    def button_selectors(labels):
        selectors = []
        for label in labels:
            selectors.append(f"{JOB_SCOPE}//button[name='{label}']")
        for label in labels:
            selectors.append(f"{JOB_SCOPE}//*[name='{label}']")
        return tuple(selectors)

    def on_jobs_page(names):
        lowered = [name.lower() for name in names]
        markers = ("all filters", "todos os filtros",
                   "describe the job you want", "filter by",
                   "jobs filters", "search by title",
                   "title, skill or company",
                   "cargo, competência ou empresa", "date posted",
                   "data de publicação")
        if any(marker in name for name in lowered for marker in markers):
            return True
        if any(JOB_RESULTS_COUNT.search(name) for name in names):
            return True
        return bool(parse_job_cards(names))

    def read_state(fresh=False):
        invalidate_finds()
        names = read_names(fresh_first=fresh)
        on_page = on_jobs_page(names)
        stop = None
        if not on_page:
            for marker in RESUME_STOP_MARKERS:
                result = find(f"{JOB_SCOPE}//*[name*='{marker}']")
                stop = _resume_stop_marker(names_of(result))
                if stop:
                    break
        return {"names": names, "on_page": on_page, "stop": stop,
                "error": last_read_error["error"]}

    def check_stop(state, ring):
        if state.get("stop"):
            raise _JobFailure(
                f"stop declared: {state['stop']} surface detected",
                ring, stop=state["stop"])

    def jobs_link_selectors():
        return (f"{JOB_SCOPE}//link[name='Jobs']",
                f"{JOB_SCOPE}//link[name='Vagas']",
                f"{JOB_SCOPE}//listitem[name='Jobs']//link")

    def ensure_jobs(ring):
        deadline = clock() + wait_timeout
        clicks = 0
        launched = False
        reloads = 0
        while True:
            state = read_state(fresh=clicks == 0 and not launched)
            check_stop(state, ring)
            if state["on_page"]:
                return state
            if reloads < 3 and len(state["names"]) < 40 \
                    and try_act_first(
                        (f"{JOB_SCOPE}//button[name='Reload']",),
                        "Reload", ring):
                reloads += 1
                recoveries.append(
                    {"ring": ring, "attempt": reloads,
                     "reason": "sparse surface reloaded"})
                sleep(max(poll_interval, 3.0))
                continue
            if clicks < max_attempts and try_act_first(
                    jobs_link_selectors(), "Jobs link", ring):
                clicks += 1
                if clicks > 1:
                    recoveries.append(
                        {"ring": ring, "attempt": clicks,
                         "reason": "jobs page reopened"})
                sleep(min(poll_interval, 1.0))
                continue
            if not launched and not state["names"]:
                launched = True
                result = launcher()
                if isinstance(result, dict) and result.get("ok"):
                    recoveries.append(
                        {"ring": ring, "attempt": clicks + 1,
                         "reason": "external browser launched"})
                    sleep(min(poll_interval, 1.0))
                    continue
            if clock() >= deadline:
                raise _JobFailure(
                    "timed out reaching the jobs page "
                    f"(names={len(state['names'])} "
                    f"sample={state['names'][:5]} "
                    f"error={state.get('error') or 'none'})", ring)
            sleep(poll_interval)

    def query_box_selectors():
        return (
            f"{JOB_SCOPE}//text[name='Describe the job you want']",
            f"{JOB_SCOPE}//*[name='Describe the job you want']",
            f"{JOB_SCOPE}//combobox[name*='Search by title']",
            f"{JOB_SCOPE}//text[name*='Title, skill']",
            f"{JOB_SCOPE}//text[name='Search jobs']",
        )

    def location_box_selectors():
        return (
            f"{JOB_SCOPE}//combobox[name*='City, state, or zip']",
            f"{JOB_SCOPE}//combobox[name='Location']",
            f"{JOB_SCOPE}//combobox[name*='Cidade, estado']",
        )

    def set_first(selectors, value, label, ring):
        selector, _ = first_selector(selectors, fresh_first=True)
        if not selector:
            return False
        result = desktop_fn("set", selector, value=value)
        invalidate_finds()
        if not isinstance(result, dict) or not (
                result.get("ok") or result.get("set")):
            recoveries.append(
                {"ring": ring, "attempt": 1,
                 "reason": f"{label} set failed; recovering"})
            return False
        return True

    def fill_search(ring):
        filled = set_first(query_box_selectors(), config["query"],
                           "job search query", ring)
        if not filled:
            return False
        if config["location"] and not first_selector(
                (f"{JOB_SCOPE}//button[name='Location "
                f"{config['location']}']",))[0]:
            if not set_first(location_box_selectors(),
                             config["location"],
                             "job search location", ring):
                opened = try_act_first(
                    (f"{JOB_SCOPE}//button[name*='Location ']",
                     f"{JOB_SCOPE}//button[name='Location']",
                     f"{JOB_SCOPE}//button[name*='Localidade']"),
                    "Location", ring)
                if opened:
                    sleep(min(poll_interval, 0.5))
                    set_first(location_box_selectors(),
                              config["location"],
                              "job search location", ring)
        desktop_fn("enter", "")
        invalidate_finds()
        sleep(max(poll_interval, 2.0))
        return True

    def results_count(names):
        for name in names:
            match = JOB_RESULTS_COUNT.search(name)
            if match:
                return int(match.group(1).replace(",", "").replace(".", ""))
        return None

    def wait_results(ring):
        deadline = clock() + wait_timeout
        while True:
            state = read_state()
            check_stop(state, ring)
            if state["on_page"] and (
                    results_count(state["names"]) is not None
                    or parse_job_cards(state["names"])
                    or any("all filters" in name.lower()
                           or "todos os filtros" in name.lower()
                           for name in state["names"])):
                return state
            if clock() >= deadline:
                return state
            sleep(poll_interval)

    def emit_ring(ring, ring_started, **fields):
        event = {"event": "ring", "ring": ring,
                 "elapsed_ms": elapsed_ms(ring_started)}
        event.update(fields)
        rings.append(event)
        emit_event(event)
        try:
            log_path = _migrate_legacy_file(os.path.join(
                os.path.expanduser("~"), "Downloads",
                "job-rings.jsonl"))
            record = dict(event)
            record["phase"] = config["phase"]
            record["at"] = time.strftime("%Y-%m-%dT%H:%M:%S")
            with open(log_path, "a", encoding="utf-8") as log:
                log.write(json.dumps(record, ensure_ascii=False) + "\n")
        except Exception:
            pass
        return event

    def configure_filters_ring():
        ring = "configure_filters"
        ring_started = clock()
        attempts = 0
        results_kept = False
        while True:
            attempts += 1
            if attempts > max_attempts:
                raise _JobFailure(
                    f"ring {ring} exceeded {max_attempts} attempts", ring)
            state = ensure_jobs(ring)
            if results_count(state["names"]) is not None or any(
                    "all filters" in name.lower()
                    for name in state["names"]):
                results_kept = True
                recoveries.append(
                    {"ring": ring, "attempt": attempts,
                     "reason": "results already open; search kept"})
                break
            if try_act_first(
                    button_selectors(("Show results",
                                      "Exibir resultados")),
                    "Show results", ring):
                recoveries.append(
                    {"ring": ring, "attempt": attempts,
                     "reason": "filters panel closed before search"})
                sleep(min(poll_interval, 1.0))
            if not first_selector(query_box_selectors())[0]:
                if try_act_first(jobs_link_selectors(), "Jobs link",
                                 ring):
                    recoveries.append(
                        {"ring": ring, "attempt": attempts,
                         "reason": "jobs page reopened for search box"})
                    sleep(max(poll_interval, 2.0))
            if fill_search(ring):
                break
            recoveries.append(
                {"ring": ring, "attempt": attempts,
                 "reason": "search box missing; closing panel"})
            if not try_act_first(
                    button_selectors(("Show results",
                                      "Exibir resultados")),
                    "Close panel", ring):
                try_act_first(jobs_link_selectors(), "Jobs link", ring)
            sleep(max(poll_interval, 2.0))
        if not results_kept:
            state = wait_results(ring)
        check_stop(state, ring)
        modal_open = any(
            "jobs filters" in name.lower()
            or "show results" in name.lower()
            for name in state["names"])
        for _attempt in range(0 if modal_open else 4):
            if not try_act_first(
                    button_selectors(("All filters", "Todos os filtros")),
                    "All filters", ring):
                break
            for _ in range(2):
                sleep(max(poll_interval, 2.0))
                panel = read_state()
                if any("jobs filters" in name.lower()
                       or "show results" in name.lower()
                       for name in panel["names"]):
                    modal_open = True
                    break
            if modal_open:
                break
            recoveries.append(
                {"ring": ring, "attempt": attempts,
                 "reason": "filters panel did not open; retrying"})
        if modal_open and try_act_first(
                button_selectors(("Reset",)), "Reset filters", ring):
            recoveries.append(
                {"ring": ring, "attempt": attempts,
                 "reason": "filters reset before configuring"})
            sleep(max(poll_interval, 1.0))
            if try_act_first(
                    button_selectors(("All filters", "Todos os filtros")),
                    "All filters reopen", ring):
                sleep(max(poll_interval, 2.0))
        applied = []
        missing = []
        filter_order = ("easy_apply", "date_posted", "remote",
                        "experience_level", "job_type",
                        "under_10_applicants", "sort_by")
        ordered_filters = [
            (key, config["filters"][key]) for key in filter_order
            if key in config["filters"]]
        ordered_filters += [
            (key, value) for key, value in config["filters"].items()
            if key not in filter_order]
        for key, value in ordered_filters:
            values = value if isinstance(value, list) else [value]
            for item in values:
                if item is False:
                    continue
                labels = JOB_FILTER_LABELS[key][item]
                if not modal_open and key in JOB_FILTER_CHIPS:
                    if try_act_first(
                            button_selectors(JOB_FILTER_CHIPS[key]),
                            f"filter chip {key}", ring):
                        sleep(min(poll_interval, 0.5))
                selectors = []
                if key in ("easy_apply", "under_10_applicants") \
                        and not modal_open:
                    chip = ("Filter by Easy Apply"
                            if key == "easy_apply"
                            else "Filter by Under 10 applicants")
                    selectors.append(
                        f"{JOB_SCOPE}//checkbox[name='{chip}']")
                for label in labels:
                    selectors.append(
                        f"{JOB_SCOPE}//checkbox[name='{label}']")
                for label in labels:
                    selectors.append(
                        f"{JOB_SCOPE}//button[name='{label}']")
                for label in labels:
                    selectors.append(
                        f"{JOB_SCOPE}//*[name='{label}']")
                if key == "easy_apply" and not modal_open:
                    selector, result = first_selector(tuple(selectors))
                    if not selector:
                        missing.append({
                            "filter": key, "value": item,
                            "reason": "easy apply chip and all filters "
                                      "modal not found; card-level "
                                      "Easy Apply not clicked"})
                        continue
                    try:
                        act_selector(selector, "filter easy_apply", ring)
                    except _JobFailure as exc:
                        missing.append({"filter": key, "value": item,
                                        "reason": exc.error})
                        continue
                    applied.append({
                        "filter": key, "value": item,
                        "label": "Filter by Easy Apply",
                        "ambiguous": bool(result.get("ambiguous"))})
                    sleep(min(poll_interval, 0.5))
                    continue
                selector, result = first_selector(tuple(selectors))
                if not selector:
                    missing.append({"filter": key, "value": item,
                                    "reason": "element not found"})
                    continue
                try:
                    act_selector(selector, f"filter {key}", ring)
                except _JobFailure:
                    sleep(max(poll_interval, 1.0))
                    selector, result = first_selector(tuple(selectors))
                    if not selector:
                        missing.append({"filter": key, "value": item,
                                        "reason": "element lost on retry"})
                        continue
                    try:
                        act_selector(selector, f"filter {key}", ring)
                    except _JobFailure as exc:
                        missing.append({"filter": key, "value": item,
                                        "reason": exc.error})
                        continue
                verified = checked_of(result)
                if verified is not None:
                    _sel, after = first_selector(
                        tuple(selectors), fresh_first=True)
                    state_after = checked_of(after)
                    if state_after is False:
                        sleep(max(poll_interval, 1.0))
                        _sel, after = first_selector(
                            tuple(selectors), fresh_first=True)
                        state_after = checked_of(after)
                    if state_after is False:
                        missing.append({
                            "filter": key, "value": item,
                            "reason": "filter did not stay selected"})
                        continue
                    verified = state_after
                applied.append({
                    "filter": key, "value": item,
                    "label": labels[0],
                    "verified": verified,
                    "ambiguous": bool(result.get("ambiguous"))})
                sleep(min(poll_interval, 0.5))
        if modal_open:
            selector, _result = first_selector(
                button_selectors(("Show results", "Exibir resultados",
                                  "Done", "Concluir", "Apply filters",
                                  "Aplicar filtros")),
                fresh_first=True)
            shown = None
            if selector:
                try:
                    shown = act_selector(selector, "Show results", ring,
                                         mode="click")
                except _JobFailure:
                    try:
                        shown = act_selector(selector, "Show results", ring)
                    except _JobFailure:
                        shown = None
            if not shown:
                recoveries.append(
                    {"ring": ring, "attempt": attempts,
                     "reason": "filters modal closed before show results"})
            sleep(max(poll_interval, 2.0))
        state = read_state(fresh=True)
        chips = [name for name in state["names"]
                 if name.lower().startswith("filter by")]
        emit_ring(ring, ring_started, applied=applied, missing=missing,
                  modal_open=modal_open, attempts=attempts,
                  chips=chips,
                  results_count=results_count(state["names"]),
                  query=config["query"], location=config["location"])

    def filters_present(names):
        lowered = [name.lower() for name in names]
        markers = []
        filters = config["filters"]
        if filters.get("easy_apply"):
            markers.append("filter by easy apply")
        if filters.get("date_posted") == "past_month":
            markers.append("filter by past month")
        if filters.get("date_posted") == "past_week":
            markers.append("filter by past week")
        if filters.get("date_posted") == "past_24_hours":
            markers.append("filter by past 24 hours")
        if "senior" in (filters.get("experience_level") or []):
            markers.append("filter by senior")
        return bool(markers) and all(
            any(marker in name for name in lowered)
            for marker in markers)

    def ensure_filtered(ring):
        state = ensure_jobs(ring)
        if filters_present(state["names"]) \
                or parse_job_cards(state["names"]):
            return state
        recoveries.append(
            {"ring": ring, "attempt": 1,
             "reason": "filters lost before ring; reconfiguring"})
        configure_filters_ring()
        sleep(max(poll_interval, 2.0))
        return ensure_jobs(ring)

    def search_ring():
        ring = "search"
        ring_started = clock()
        state = ensure_filtered(ring)
        already = results_count(state["names"]) is not None or bool(
            parse_job_cards(state["names"]))
        if not already:
            attempts = 0
            while not fill_search(ring):
                attempts += 1
                if attempts > max_attempts:
                    raise _JobFailure(
                        f"ring {ring} exceeded {max_attempts} attempts",
                        ring)
                recoveries.append(
                    {"ring": ring, "attempt": attempts,
                     "reason": "search box missing; reopening jobs page"})
                ensure_jobs(ring)
            state = wait_results(ring)
        check_stop(state, ring)
        emit_ring(ring, ring_started, query=config["query"],
                  location=config["location"],
                  results_count=results_count(state["names"]),
                  cards_visible=len(parse_job_cards(state["names"])),
                  already_searched=already)

    def collect_ring():
        ring = "collect"
        ring_started = clock()
        attempts = 0
        cards = []
        while True:
            attempts += 1
            state = ensure_filtered(ring) if attempts == 1 \
                else ensure_jobs(ring)
            check_stop(state, ring)
            cards = parse_job_cards(state["names"])
            if cards or attempts > max_attempts:
                break
            recoveries.append(
                {"ring": ring, "attempt": attempts,
                 "reason": "no job cards visible; waiting and rereading"})
            sleep(poll_interval)
        ranked = []
        for position, card in enumerate(cards):
            match = match_job(card, config["terms"])
            ranked.append((position, dict(
                card, match_score=match["score"],
                matched_terms=match["matched_terms"],
                match_ratio=match["ratio"])))
        ranked.sort(key=lambda item: (-item[1]["match_score"], item[0]))
        collected = [card for _, card in ranked[:config["limit"]]]
        jobs.clear()
        jobs.extend(collected)
        emit_ring(ring, ring_started, count=len(collected),
                  total_parsed=len(cards), attempts=attempts,
                  jobs=[card["title"] for card in collected])
        return collected

    def modal_names():
        return read_names(
            roles=("text", "button", "radiobutton", "checkbox",
                   "combobox", "link", "listitem"), fresh_first=True)

    def modal_open(names):
        lowered = [name.strip().lower() for name in names]
        markers = ("submit application", "contact info",
                   "additional questions", "work authorization",
                   "review your application", "enviar candidatura",
                   "informações de contato", "perguntas adicionais")
        has_marker = any(marker == name or marker in name
                         for name in lowered for marker in markers)
        has_dismiss = any(name == "dismiss" or name.startswith("dismiss ")
                          or name == "fechar" or name.startswith("fechar ")
                          for name in lowered)
        return bool(parse_modal_stage(names)) or (
            has_marker and (has_dismiss
                            or bool(_resume_pdf_names(names))))

    def modal_controls(names):
        keep = []
        for name in names or []:
            lowered = str(name).strip().lower()
            if len(lowered) > 120:
                continue
            if any(marker in lowered for marker in (
                    "next", "review", "submit", "continue", "dismiss",
                    "resume", "currículo", ".pdf", "avançar", "revisar",
                    "enviar candidatura", "continuar")):
                if name not in keep:
                    keep.append(name)
        return keep[:20]

    def confirmation_in(names):
        lowered = [name.lower() for name in names]
        return any(marker in name for name in lowered
                   for marker in JOB_CONFIRMATIONS)

    def question_in(names):
        lowered = [name.strip().lower() for name in names]
        if ("please enter a valid phone number" in lowered
                or "mobile phone number*" in lowered):
            return "Mobile phone number*"
        for name in names:
            for segment in _job_segments([name]):
                if JOB_QUESTION.search(segment) \
                        and segment.lower() not in JOB_CHROME \
                        and "helpful" not in segment.lower() \
                        and "working with us in the future" not in segment.lower() \
                        and "feedback" not in segment.lower():
                    return segment
        return None

    def questions_in(names):
        found = []
        for name in names or []:
            for segment in _job_segments([name]):
                if "?" in segment and len(segment) <= 200 \
                        and segment.lower() not in JOB_CHROME \
                        and "helpful" not in segment.lower() \
                        and segment not in found:
                    found.append(segment)
        return found

    def close_modal(ring):
        try:
            closed = try_act_first(
                button_selectors(("Done", "Dismiss", "Concluir")),
                "Close modal", ring)
        except _JobFailure:
            return False
        if closed:
            sleep(min(poll_interval, 0.5))
            try:
                try_act_first(button_selectors(("Save", "Salvar")),
                              "Save draft", ring)
            except _JobFailure:
                pass
            sleep(min(poll_interval, 0.5))
        return bool(closed)

    def most_recent_resume(names):
        pdfs = _resume_pdf_names(names)
        if not pdfs:
            return None

        def date_key(filename):
            match = re.search(r"(\d{4}-\d{2}-\d{2})", filename)
            return match.group(1) if match else ""

        return sorted(
            pdfs,
            key=lambda name: (date_key(name), "lean" in name.lower()))[-1]

    def database_record(record):
        if database_fn is None:
            return
        try:
            result = database_fn("record_application", record)
        except Exception as exc:
            result = {"ok": False, "error": str(exc)}
        if isinstance(result, dict) and result.get("ok"):
            database["recorded"] += 1
            record["database_recorded"] = True
        else:
            error = _cap_str(
                result.get("error") if isinstance(result, dict)
                else "database returned no result", 300)
            database["errors"].append(error)
            record["database_recorded"] = False
            record["database_error"] = error

    def database_tracker(counts):
        if database_fn is None or not counts:
            return
        try:
            result = database_fn("record_tracker", counts)
        except Exception as exc:
            result = {"ok": False, "error": str(exc)}
        if isinstance(result, dict) and result.get("ok"):
            database["tracker_recorded"] = True
        else:
            database["errors"].append(_cap_str(
                result.get("error") if isinstance(result, dict)
                else "database returned no result", 300))

    def database_navigation(url):
        clean = sanitize_navigation_url(url)
        if not clean or clean == navigation_seen["url"]:
            return
        now = clock()
        duration = int((now - navigation_seen["at"]) * 1000) \
            if navigation_seen["at"] is not None else 0
        navigation_seen.update(url=clean, at=now)
        if database_fn is None:
            return
        event = {"surface": "career", "url": clean,
                 "duration_ms": duration,
                 "sla_ms": navigation_sla_ms("career", clean),
                 "status": "observed", "source": "operator"}
        try:
            result = database_fn("record_navigation", event)
        except Exception as exc:
            result = {"ok": False, "error": str(exc)}
        if isinstance(result, dict) and result.get("ok"):
            database["navigation_recorded"] += 1
        else:
            database["errors"].append(_cap_str(
                result.get("error") if isinstance(result, dict)
                else "database returned no result", 300))

    def apply_one(job):
        ring = "apply"
        started_one = clock()
        record = {"title": job["title"], "company": job["company"],
                  "location": job["location"], "status": "skipped",
                  "question": None, "resume_used": None,
                  "submitted_at": None, "verified": False,
                  "attempts": 0, "modal_controls": [],
                  "stage": None, "stage_total": None, "stages": [],
                  "answers_used": [], "answers_detail": [],
                  "pending_question": None, "pending_questions": []}

        def note_stage(names, status=None):
            parsed = parse_modal_stage(names)
            if not parsed:
                return
            if (parsed["stage"] == record["stage"]
                    and parsed["stage_total"] == record["stage_total"]
                    and status is None):
                return
            record["stage"] = parsed["stage"]
            record["stage_total"] = parsed["stage_total"]
            entry = {"stage": parsed["stage"],
                     "stage_total": parsed["stage_total"],
                     "label": parsed["label"], "at": wall_clock(),
                     "status": status or "in_progress",
                     "controls": modal_controls(names)}
            record["stages"].append(entry)
            emit_event({"event": "ring", "ring": "apply_stage",
                        "title": record["title"],
                        "company": record["company"], **entry})
            if registry_path:
                try:
                    with open(registry_path, "a",
                              encoding="utf-8") as log:
                        log.write(json.dumps({
                            "title": record["title"],
                            "company": record["company"],
                            "location": record["location"],
                            "resume_used": record["resume_used"],
                            **entry}, ensure_ascii=False) + "\n")
                except Exception:
                    pass
        if job.get("applied"):
            record["status"] = "already_applied"
            record["elapsed_ms"] = elapsed_ms(started_one)
            database_record(record)
            return record
        title = _job_selector_text(job["title"])
        company = _job_selector_text(job["company"])
        fragment = title
        if job.get("verified") and company:
            fragment = f"{title} (Verified job) {company}"
        elif company:
            fragment = f"{title} {company}"
        card_selectors = (
            f"{JOB_SCOPE}//button[name*='{fragment}']",
            f"{JOB_SCOPE}//button[name*='{title}']",
            f"{JOB_SCOPE}//link[name='{title}']",
            f"{JOB_SCOPE}//listitem[name*='{fragment}']",
            f"{JOB_SCOPE}//listitem[name*='{title}']",
        )
        easy_selectors = tuple(
            f"{JOB_SCOPE}//{role}[name='{label}']"
            for role in ("button", "link", "text")
            for label in ("Easy Apply to this job", "Easy Apply",
                          "Candidatura simplificada", "Continue",
                          "Continue application",
                          "Resume application"))
        actionable_selectors = tuple(
            f"{JOB_SCOPE}//{role}[name='{label}']"
            for role in ("button", "link")
            for label in ("Easy Apply to this job", "Easy Apply",
                          "Candidatura simplificada", "Continue",
                          "Continue application",
                          "Resume application"))

        def detail_ready_in(names):
            short_names = [
                name for name in names
                if name and len(name) <= 80
                and "Dismiss" not in name]
            title_signal = any(
                name == job["title"]
                or name.startswith(job["title"] + " ")
                for name in short_names)
            company_signal = any(
                name == job["company"]
                or (len(name) >= 3
                    and job["company"].endswith(name))
                for name in short_names)
            same_title = any(
                other is not job
                and other.get("title") == job["title"]
                for other in jobs)
            return title_signal and (company_signal or not same_title)

        for attempt in range(1, JOB_APPLY_MAX_ATTEMPTS + 1):
            record["attempts"] = attempt
            ensure_filtered(ring)
            names = modal_names()
            if not (detail_ready_in(names)
                    and first_selector(actionable_selectors)[0]):
                try:
                    card = try_act_first(card_selectors, "job card",
                                         ring, mode="click")
                except _JobFailure:
                    card = None
                if not card:
                    record["status"] = "card_not_found"
                    break
                sleep(min(poll_interval, 1.0))
            names = []
            detail_ready = False
            for _poll in range(8):
                names = modal_names()
                detail_ready = detail_ready_in(names)
                if detail_ready and first_selector(
                        actionable_selectors)[0]:
                    break
                if detail_ready and any(
                        name.lower() in ("applied",
                                         "candidatura realizada",
                                         "apply on company website")
                        for name in names):
                    break
                sleep(max(poll_interval, 1.5))
            record["modal_controls"] = modal_controls(names)
            if not detail_ready:
                record["status"] = "detail_not_loaded"
                if attempt < JOB_APPLY_MAX_ATTEMPTS:
                    recoveries.append(
                        {"ring": ring, "attempt": attempt,
                         "reason": "detail pane did not match job; "
                                   "reselecting card"})
                    continue
                break
            easy = None
            easy_errors = []
            for selector in easy_selectors:
                if not first_selector((selector,))[0]:
                    continue
                try:
                    easy = try_act_first((selector,), "Easy Apply",
                                         ring, mode="act")
                except _JobFailure as exc:
                    easy_errors.append(exc.error)
                    easy = None
                    continue
                if easy:
                    break
            if not easy:
                names = modal_names()
                record["modal_controls"] = modal_controls(names)
                if easy_errors:
                    record["modal_controls"] = (
                        record["modal_controls"] + easy_errors)[:20]
                record["status"] = (
                    "already_applied"
                    if any(name.lower() in ("applied",
                                            "candidatura realizada")
                           for name in names)
                    else "skipped_not_easy_apply")
                break
            for _poll in range(8):
                sleep(max(poll_interval, 1.0))
                if modal_open(modal_names()):
                    break
            else:
                if first_selector(actionable_selectors)[0]:
                    try:
                        try_act_first(actionable_selectors,
                                      "Easy Apply", ring)
                    except _JobFailure:
                        pass
                    for _poll in range(8):
                        sleep(max(poll_interval, 1.0))
                        if modal_open(modal_names()):
                            break
            resume_used = None
            submitted = False
            modal_lost = False
            previous_signature = None
            stuck_steps = 0
            answers_used = record.setdefault("answers_used", [])
            phone_attempt = [0]
            location_attempt = [0]
            question_attempts = {}

            def set_field(selectors, value):
                selector, _found = first_selector(selectors)
                if not selector:
                    return False
                result = desktop_fn("set", selector, value)
                invalidate_finds()
                return bool(isinstance(result, dict)
                            and result.get("ok"))

            def answer_question(question, names):
                lowered = question.lower()
                answers = config.get("answers") or {}

                def note_answer(question_type, skill, answer, basis,
                                source):
                    detail = {
                        "question": question,
                        "question_type": question_type,
                        "skill": skill,
                        "answer": answer,
                        "basis": basis,
                        "source": source,
                    }
                    if detail not in record["answers_detail"]:
                        record["answers_detail"].append(detail)

                def profile_answer(question_type, skill=None):
                    normalized = _database_normalized(question)
                    for item in answers.get("profile_answers") or []:
                        if not isinstance(item, dict):
                            continue
                        if item.get("question_type") != question_type:
                            continue
                        if skill is not None and _database_normalized(
                                item.get("skill")) != skill:
                            continue
                        if skill is None and _database_normalized(
                                item.get("question_normalized")
                                or item.get("question_text")) != normalized:
                            continue
                        if item.get("answer_text"):
                            return item
                    return None
                if "phone" in lowered:
                    phone = answers.get("phone") or ""
                    if not phone:
                        return None
                    digits = re.sub(r"\D", "", phone)
                    if digits.startswith("55") and len(digits) > 11:
                        candidates = [(digits[2:], "national"),
                                      ("+" + digits, "international")]
                    else:
                        candidates = [(phone, "as_given")]
                    invalid = any(
                        "valid phone" in name.lower() for name in names)
                    if phone_attempt[0] and not invalid:
                        return "proceed"
                    if phone_attempt[0] >= len(candidates):
                        return None
                    value, form = candidates[phone_attempt[0]]
                    phone_attempt[0] += 1
                    filled = set_field((
                        f"{JOB_SCOPE}//text"
                        "[name='Mobile phone number*']",
                        f"{JOB_SCOPE}//text"
                        "[name='Mobile phone number']",
                        f"{JOB_SCOPE}//edit"
                        "[name='Mobile phone number*']",
                        f"{JOB_SCOPE}//textbox"
                        "[name*='Mobile phone number']",
                    ), value)
                    if not filled:
                        return None
                    answers_used.append(f"phone:{form}")
                    note_answer("phone", None, "[declared]",
                                "declared contact form", "declared")
                    sleep(min(poll_interval, 0.5))
                    return "continue"
                if "years" in lowered and (
                        "experience" in lowered
                        or "work" in lowered):
                    skill = "total"
                    for marker in ("python", "sql", "elixir",
                                   "phoenix", "rust", "javascript",
                                   "java", "aws", "cloud"):
                        if marker in lowered:
                            skill = marker
                            break
                    phase = question_attempts.get(question, 0)
                    if phase in (1, 3):
                        question_attempts[question] = phase + 1
                        return "proceed"
                    if phase >= 4:
                        return None
                    question_attempts[question] = phase + 1
                    profile = profile_answer("years_experience", skill)
                    years = str(profile.get("answer_text")) if profile \
                        else "5"
                    basis = profile.get("basis") if profile else \
                        "declared institute and resume history"
                    source = "database" if profile else "declared"
                    filled = set_field((
                        f"{JOB_SCOPE}//text[name='{question}']",
                        f"{JOB_SCOPE}//edit[name='{question}']",
                        f"{JOB_SCOPE}//textbox[name='{question}']",
                        f"{JOB_SCOPE}//combobox[name='{question}']",
                    ), years)
                    if not filled:
                        return None
                    answers_used.append(f"years:{skill}={years}")
                    note_answer("years_experience", skill, years,
                                basis, source)
                    sleep(min(poll_interval, 0.5))
                    return "continue"
                profile = profile_answer("question")
                known = (answers.get("questions") or {}).get(question) \
                    or (profile.get("answer_text") if profile else None)
                if known:
                    phase = question_attempts.get(question, 0)
                    if phase in (1, 3):
                        question_attempts[question] = phase + 1
                        return "proceed"
                    if phase >= 4:
                        return None
                    question_attempts[question] = phase + 1
                    filled = set_field((
                        f"{JOB_SCOPE}//text[name='{question}']",
                        f"{JOB_SCOPE}//edit[name='{question}']",
                        f"{JOB_SCOPE}//textbox[name='{question}']",
                        f"{JOB_SCOPE}//combobox[name='{question}']",
                    ), known)
                    if not filled:
                        return None
                    answers_used.append("question")
                    note_answer(
                        "question", None, known,
                        profile.get("basis") if profile else
                        "declared profile answer",
                        "database" if profile else "declared")
                    sleep(min(poll_interval, 0.5))
                    return "continue"
                if "current location" in lowered \
                        or "localização atual" in lowered:
                    location = answers.get("location") or ""
                    if not location:
                        return None
                    if location_attempt[0] in (1, 3):
                        location_attempt[0] += 1
                        return "proceed"
                    if location_attempt[0] >= 4:
                        return None
                    location_attempt[0] += 1
                    filled = set_field((
                        f"{JOB_SCOPE}//text[name='{question}']",
                        f"{JOB_SCOPE}//edit[name='{question}']",
                        f"{JOB_SCOPE}//textbox[name='{question}']",
                        f"{JOB_SCOPE}//combobox[name='{question}']",
                    ), location)
                    if not filled:
                        return None
                    answers_used.append("location")
                    note_answer("current_location", None, "[declared]",
                                "declared current location", "declared")
                    sleep(max(poll_interval, 1.0))
                    head = location.split(",")[0].strip().lower()
                    for name in modal_names():
                        if name.lower().startswith(head) \
                                and name != question:
                            try:
                                picked = try_act_first((
                                    f"{JOB_SCOPE}//listitem"
                                    f"[name='{name}']",
                                    f"{JOB_SCOPE}//option"
                                    f"[name='{name}']",
                                    f"{JOB_SCOPE}//button"
                                    f"[name='{name}']",
                                    f"{JOB_SCOPE}//text"
                                    f"[name='{name}']",
                                ), "location suggestion", ring,
                                    mode="click")
                            except _JobFailure:
                                picked = None
                            if picked:
                                break
                    else:
                        desktop_fn("enter", "")
                        invalidate_finds()
                    sleep(min(poll_interval, 0.5))
                    return "continue"
                return None
            for _step in range(JOB_APPLY_MAX_STEPS):
                names = modal_names()
                for _wait in range(8):
                    if len(names) >= 40 or confirmation_in(names) \
                            or modal_open(names):
                        break
                    sleep(max(poll_interval, 2.0))
                    names = modal_names()
                try:
                    log_path = _migrate_legacy_file(os.path.join(
                        os.path.expanduser("~"), "Downloads",
                        "job-modal.jsonl"))
                    with open(log_path, "a", encoding="utf-8") as log:
                        log.write(json.dumps({
                            "title": job["title"], "step": _step,
                            "names": [name for name in names
                                      if name and len(name) <= 120][:120],
                            "at": time.strftime("%Y-%m-%dT%H:%M:%S")},
                            ensure_ascii=False) + "\n")
                except Exception:
                    pass
                note_stage(names)
                signature = tuple(modal_controls(names))
                if signature and signature == previous_signature:
                    stuck_steps += 1
                else:
                    stuck_steps = 0
                previous_signature = signature
                record["modal_controls"] = list(signature)
                if confirmation_in(names):
                    note_stage(names, status="sent")
                    record.update(status="sent", verified=True,
                                  resume_used=resume_used or "saved",
                                  submitted_at=wall_clock())
                    close_modal(ring)
                    break
                if not modal_open(names):
                    if len(names) < 40:
                        modal_lost = True
                        recoveries.append(
                            {"ring": ring, "attempt": attempt,
                             "reason": "apply surface sparse; "
                                       "reopening job"})
                    record.update(status="blocked_no_advance",
                                  resume_used=resume_used)
                    break
                if record.get("stage") and record.get("stage") < (
                        record.get("stage_total") or 99):
                    stage_questions = []
                    first_question = question_in(names)
                    if first_question and "phone" in \
                            first_question.lower():
                        stage_questions.append(first_question)
                    for candidate in questions_in(names):
                        normalized = candidate.rstrip("*").strip()
                        if normalized not in stage_questions:
                            stage_questions.append(normalized)
                    filled_any = False
                    pending = None
                    for question in stage_questions:
                        answered = answer_question(question, names)
                        if answered == "continue":
                            filled_any = True
                        elif answered != "proceed":
                            pending = question
                            break
                    if pending:
                        record.update(
                            status="pending_question",
                            question=pending,
                            pending_question=pending,
                            pending_questions=stage_questions,
                            resume_used=resume_used)
                        break
                    if filled_any:
                        continue
                if resume_used is None or stuck_steps:
                    candidate = most_recent_resume(names)
                    if candidate:
                        selectors = (
                            f"{JOB_SCOPE}//radiobutton"
                            f"[name='PDF {candidate}']",
                            f"{JOB_SCOPE}//container"
                            f"[name='PDF {candidate}']",
                            f"{JOB_SCOPE}//button"
                            f"[name='PDF {candidate}']",
                            f"{JOB_SCOPE}//radiobutton"
                            f"[name='{candidate}']",
                            f"{JOB_SCOPE}//container"
                            f"[name='{candidate}']",
                            f"{JOB_SCOPE}//*[name='{candidate}']",
                            f"{JOB_SCOPE}//radiobutton"
                            f"[name*='{candidate}']",
                            f"{JOB_SCOPE}//*[name*='{candidate}']",
                        )
                        selector, found = first_selector(selectors)
                        if selector and "radiobutton" not in selector \
                                and record.get("stage") == \
                                record.get("stage_total"):
                            resume_used = candidate
                        elif selector and not (
                                stuck_steps
                                and checked_of(found) is True):
                            try:
                                act_selector(
                                    selector, "saved resume", ring,
                                    mode="click" if stuck_steps
                                    else "act")
                            except _JobFailure:
                                resume_used = candidate
                            else:
                                sleep(min(poll_interval, 0.5))
                                _, after = first_selector((selector,))
                                if checked_of(after) is False:
                                    try:
                                        act_selector(
                                            selector, "saved resume",
                                            ring, mode="click")
                                    except _JobFailure:
                                        pass
                                    sleep(min(poll_interval, 0.5))
                                    _, after = first_selector(
                                        (selector,))
                                if checked_of(after) is False:
                                    for fallback in selectors:
                                        if fallback == selector:
                                            continue
                                        found_fallback, _ = \
                                            first_selector((fallback,))
                                        if not found_fallback:
                                            continue
                                        try:
                                            act_selector(
                                                found_fallback,
                                                "saved resume", ring,
                                                mode="click")
                                        except _JobFailure:
                                            continue
                                        sleep(min(poll_interval, 0.5))
                                        _, after = first_selector(
                                            (found_fallback,))
                                        if checked_of(after) is not False:
                                            break
                                resume_used = candidate
                        elif selector:
                            resume_used = candidate
                advance = None
                advance_label = None
                for labels in (("Submit application",
                                "Enviar candidatura"),
                               ("Review", "Revisar"),
                               ("Next", "Avançar"),
                               ("Continue", "Continuar")):
                    selector, _ = first_selector(button_selectors(labels))
                    if selector:
                        advance = selector
                        advance_label = labels[0]
                        break
                if not advance:
                    for label, canonical in (
                            ("Submit application", "Submit application"),
                            ("Review your application", "Review"),
                            ("Continue to next step", "Next"),
                            ("Next step", "Next"),
                            ("Enviar candidatura", "Submit application"),
                            ("Revisar candidatura", "Review"),
                            ("Continuar para", "Continue")):
                        selector, _ = first_selector((
                            f"{JOB_SCOPE}//button[name*='{label}']",))
                        if selector:
                            advance = selector
                            advance_label = canonical
                            break
                if not advance:
                    if any(name.lower() in ("dismiss", "close", "fechar")
                           for name in names):
                        record.update(status="blocked_no_advance",
                                      resume_used=resume_used)
                        close_modal(ring)
                    else:
                        modal_lost = True
                        recoveries.append(
                            {"ring": ring, "attempt": attempt,
                             "reason": "apply modal lost; reopening job"})
                    break
                try:
                    act_selector(advance, advance_label, ring,
                                 mode="act")
                except _JobFailure:
                    try:
                        act_selector(advance, advance_label, ring,
                                     mode="click")
                    except _JobFailure:
                        sleep(max(poll_interval, 1.0))
                        continue
                sleep(min(poll_interval, 1.0))
                if advance_label == "Submit application":
                    submitted = True
                    deadline = clock() + min(wait_timeout, 20.0)
                    while True:
                        names = modal_names()
                        if confirmation_in(names):
                            note_stage(names, status="sent")
                            record.update(
                                status="sent", verified=True,
                                resume_used=resume_used or "saved",
                                submitted_at=wall_clock())
                            close_modal(ring)
                            break
                        if clock() >= deadline:
                            record.update(status="sent_unverified",
                                          resume_used=resume_used)
                            break
                        sleep(poll_interval)
                    break
            else:
                record.update(status="blocked_step_limit",
                              resume_used=resume_used)
                close_modal(ring)
            if submitted:
                break
            if modal_lost and attempt < JOB_APPLY_MAX_ATTEMPTS:
                record["status"] = "skipped"
                continue
            break
        record["elapsed_ms"] = elapsed_ms(started_one)
        if registry_path:
            try:
                with open(registry_path, "a", encoding="utf-8") as log:
                    log.write(json.dumps({
                        "title": record["title"],
                        "company": record["company"],
                        "location": record["location"],
                        "status": record["status"],
                        "verified": record["verified"],
                        "question": record["question"],
                        "resume_used": record["resume_used"],
                        "submitted_at": record["submitted_at"],
                        "answers_used": record.get("answers_used", []),
                        "answers_detail": record.get(
                            "answers_detail", []),
                        "pending_question": record.get(
                            "pending_question"),
                        "pending_questions": record.get(
                            "pending_questions", []),
                        "stage": record["stage"],
                        "stage_total": record["stage_total"],
                        "stages": record["stages"],
                        "at": wall_clock()}, ensure_ascii=False) + "\n")
            except Exception:
                pass
        database_record(record)
        return record

    def apply_rings():
        sent = 0
        for job in list(jobs):
            if sent >= config["max_applications"]:
                break
            ring_started = clock()
            try:
                record = apply_one(job)
            except _JobFailure as exc:
                record = {
                    "title": job["title"], "company": job["company"],
                    "location": job["location"],
                    "status": "blocked_error", "verified": False,
                    "question": exc.error, "resume_used": None,
                    "submitted_at": None, "attempts": 0,
                    "modal_controls": [exc.error],
                    "stage": None, "stage_total": None, "stages": [],
                    "answers_used": [], "answers_detail": [],
                    "pending_question": None, "pending_questions": [],
                    "elapsed_ms": elapsed_ms(ring_started)}
                database_record(record)
                recoveries.append(
                    {"ring": "apply", "attempt": 1,
                     "reason": f"apply ring recovered: {exc.error}"})
            applications.append(record)
            if record["status"] == "sent" and record["verified"]:
                sent += 1
            emit_ring("apply", ring_started, title=record["title"],
                      company=record["company"], status=record["status"],
                      verified=record["verified"],
                      question=record["question"],
                      resume_used=record["resume_used"],
                      modal_controls=record["modal_controls"],
                      answers_used=record.get("answers_used", []),
                      answers_detail=record.get("answers_detail", []),
                      database_recorded=record.get(
                          "database_recorded"),
                      pending_question=record.get(
                          "pending_question"),
                      pending_questions=record.get(
                          "pending_questions", []),
                      stage=record["stage"],
                      stage_total=record["stage_total"],
                      stages=record["stages"],
                      submitted_at=record["submitted_at"],
                      sent_count=sent,
                      max_applications=config["max_applications"])
            if record["status"] == "pending_question":
                break
        return sent

    def tracker_ring(sent):
        ring_started = clock()
        counts = {}
        opened = False
        try:
            names = read_names(
                roles=("text", "button", "link"), fresh_first=True)
            counts = parse_tracker_counts(names)
            tracker_selectors = (
                f"{JOB_SCOPE}//link[name='Job tracker']",
                f"{JOB_SCOPE}//button[name='Job tracker']",
                f"{JOB_SCOPE}//link[name*='Job tracker']",
                f"{JOB_SCOPE}//*[name='My jobs']",
            )
            for _round in range(3):
                if counts:
                    break
                try:
                    opened = bool(try_act_first(
                        tracker_selectors, "Job tracker", "tracker",
                        mode="click"))
                except _JobFailure:
                    opened = False
                if not opened:
                    try:
                        opened = bool(try_act_first(
                            jobs_link_selectors(), "Jobs link",
                            "tracker", mode="click"))
                    except _JobFailure:
                        opened = False
                if not opened:
                    break
                sleep(max(poll_interval, 2.0))
                names = read_names(
                    roles=("text", "button", "link"),
                    fresh_first=True)
                counts = parse_tracker_counts(names)
        except Exception:
            counts = counts or {}
        database_tracker(counts)
        applied = counts.get("applied")
        emit_ring("tracker", ring_started, counts=counts,
                  applied=applied, sent_count=sent, opened=opened,
                  verified=bool(applied is not None
                                and sent > 0 and applied >= sent))
        return counts

    try:
        config = validate_job_search(payload)
    except ValueError as exc:
        return {"ok": False, "error": _cap_str(exc, 500), "ring": 0,
                "rings": rings, "jobs": jobs,
                "applications": applications, "sent_count": 0,
                "elapsed_ms": elapsed_ms()}
    try:
        if database_fn is not None:
            try:
                profile = database_fn("profile_answers", {})
            except Exception as exc:
                profile = {"ok": False, "error": str(exc)}
            if isinstance(profile, dict) and profile.get("ok"):
                answers = dict(config.get("answers") or {})
                answers["profile_answers"] = profile.get("answers") or []
                config["answers"] = answers
                database["profile_answers"] = len(
                    answers["profile_answers"])
                database["profile_elapsed_ms"] = profile.get(
                    "elapsed_ms")
            else:
                database["errors"].append(_cap_str(
                    profile.get("error") if isinstance(profile, dict)
                    else "database returned no result", 300))
        phase = config["phase"]
        if phase in ("all", "configure_filters"):
            configure_filters_ring()
        if phase in ("all", "search"):
            search_ring()
        if phase in ("all", "collect", "apply"):
            collect_ring()
        sent = 0
        tracker = {}
        if phase == "apply" or (phase == "all" and config["apply"]):
            sent = apply_rings()
            if not any(item["status"] == "pending_question"
                       for item in applications):
                tracker = tracker_ring(sent)
        return {"ok": True, "phase": phase, "query": config["query"],
                "location": config["location"],
                "filters": config["filters"], "limit": config["limit"],
                "apply": config["apply"],
                "max_applications": config["max_applications"],
                "rings": rings, "jobs": jobs, "count": len(jobs),
                "applications": applications, "sent_count": sent,
                "tracker": tracker, "database": database,
                "route": "external", "recoveries": recoveries,
                "surface_wakes": getattr(
                    desktop_fn, "surface_wakes", lambda: 0)(),
                "elapsed_ms": elapsed_ms()}
    except _JobFailure as exc:
        result = {"ok": False, "error": exc.error, "ring": exc.ring,
                  "phase": config["phase"] if config else None,
                  "query": config["query"] if config else None,
                  "filters": config["filters"] if config else {},
                  "rings": rings, "jobs": jobs, "count": len(jobs),
                  "applications": applications,
                  "sent_count": sum(
                      1 for item in applications
                      if item["status"] == "sent" and item["verified"]),
                  "database": database,
                  "route": "external", "recoveries": recoveries,
                "surface_wakes": getattr(
                    desktop_fn, "surface_wakes", lambda: 0)(),
                  "elapsed_ms": elapsed_ms()}
        if exc.stop:
            result["stop"] = exc.stop
        return result
    except Exception as exc:
        return {"ok": False,
                "error": _cap_str(f"{type(exc).__name__}: {exc}", 500),
                "ring": rings[-1]["ring"] if rings else 0,
                "rings": rings, "jobs": jobs, "count": len(jobs),
                "applications": applications,
                "sent_count": sum(
                    1 for item in applications
                    if item["status"] == "sent" and item["verified"]),
                "database": database,
                "route": "external", "recoveries": recoveries,
                "surface_wakes": getattr(
                    desktop_fn, "surface_wakes", lambda: 0)(),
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
        shot = os.path.join(tempfile.gettempdir(), "heal-screen.png")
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
    tunnel_commands = ("spy", "find", "act", "watch", "desktop",
                       "desktop_find", "desktop_act", "desktop_set",
                       "surface_run", "resume_swap", "job_search")
    tunnel_started = time.monotonic()
    try:
        if command == "targets":
            emit(targets(port, timeout))
            return 0
        if command in ("catalog", "desktop", "desktop_find",
                       "desktop_act", "desktop_set", "resume_swap",
                       "job_search", "dwb_scan_history",
                       "security_kpi_event", "log_event", "database_status",
                       "database_start", "heal_image",
                       "surface_run"):
            code = _dispatch(None, command, parsed, timeout)
        else:
            cdp = Cdp(port, timeout, url_match)
            code = _dispatch(cdp, command, parsed, timeout)
        if command in tunnel_commands:
            tunnel = _database_tunnel()
            if tunnel is not None:
                tunnel.record(
                    command, code == 0,
                    int((time.monotonic() - tunnel_started) * 1000))
                tunnel.flush(timeout=2.0)
        return code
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
            "(()=>{const steps=window.__record||[];"
            "document.removeEventListener('click',window.__recordClick,true);"
            "document.removeEventListener('keydown',window.__recordKey,true);"
            "window.__record=null;return steps})()")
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
        result = resume_swap(parsed["files"], method=parsed.get("method", "dialog"))
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "job_search":
        result = job_search(parsed["job_search"])
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "dwb_scan_history":
        result = _database_call("record_dwb_scan_history",
                                parsed["dwb_scan_history"])
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "security_kpi_event":
        payload = parsed["security_kpi_event"]
        action = ("security_kpi_counts" if payload["kind"] == "counts"
                  else "record_security_kpi_event")
        result = _database_call(action, payload)
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "log_event":
        result = _database_call("record_log_event", parsed["log_event"])
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "database_status":
        result = database_status()
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "database_start":
        result = database_start(parsed["database_boot"]["timeout_s"])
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
            "(()=>{return window.__console||'no buffer'})()")))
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
            "(()=>{const m=document.querySelector('#lang-menu');"
            "const c=document.querySelector('#lang-card');"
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
        print("lang_before", query("#lang-menu"))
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
        print("lang_after_mouse", query("#lang-menu"))
        print("card_after_mouse", query("#lang-card"))
        center = cdp.evaluate(
            "(()=>{const r=document.querySelector('#lang-card button')"
            ".getBoundingClientRect();return [r.x+r.width/2,r.y+r.height/2]})()")
        for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
            cdp.call("Input.dispatchMouseEvent", {
                "type": event_type, "x": center[0], "y": center[1],
                "button": "left", "clickCount": 1})
            time.sleep(0.2)
        time.sleep(1.5)
        print("lang_list_after_click", query("#lang-card ul"))
        print("menu_still_open", query("#profile-menu"))
        cdp.evaluate("document.querySelector('[data-geist-menu-button]').click()")
        time.sleep(1.5)
        print("menu_after_elclick", query("#profile-menu"))
        print("lang_after_elclick", query("#lang-menu"))

    elif command == "cursor_on":
        uri = "/assets/windows-cursor.png"
        print(json.dumps(cdp.evaluate(
            "(()=>{document.getElementById('virtual-cursor')?.remove();"
            "const c=document.createElement('img');c.id='virtual-cursor';"
            "c.src=" + json.dumps(uri) + ";"
            "c.style.cssText='position:fixed;left:0;top:0;width:32px;height:32px;"
            "z-index:2147483647;pointer-events:none';"
            "document.body.appendChild(c);"
            "window.__cursorMove=(e)=>{c.style.transform="
            "`translate(${e.clientX}px,${e.clientY}px)`};"
            "window.addEventListener('mousemove',window.__cursorMove,true);"
            "return 'cursor on'})()")))
    elif command == "cursor_off":
        print(json.dumps(cdp.evaluate(
            "(()=>{document.getElementById('virtual-cursor')?.remove();"
            "if(window.__cursorMove)"
            "window.removeEventListener('mousemove',window.__cursorMove,true);"
            "return 'cursor off'})()")))
    else:
        raise SystemExit("unknown command")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
