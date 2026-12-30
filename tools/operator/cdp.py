#!/usr/bin/env python3
from __future__ import annotations
import base64
import binascii
import json
import math
import os
import re
import sys
import time

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import (
    MAX_EXPRESSION_CHARS,
    MAX_SELECTOR_CHARS,
    PHASES,
    CdpError,
    _cap_log_value,
    _cap_str,
    emit,
)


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
  spy                          map surface elements by catalog role
  chat_catalog                 expand chat switcher and list dynamic chats
  chat_new                     verify empty filter, open new side chat, hold
  chat_send64 <base64>         send message in current chat, verify, hold
  chat_open64 <base64>         filter chats by exact name, open it, hold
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

environment:
  CDP_PORT       loopback CDP port, default 9222 (1-65535)
  CDP_TIMEOUT    total deadline per CDP call, default 30 (0.1-300)
  CDP_URL_MATCH  only pick a page target whose URL contains this
  CDP_TARGET_INDEX  page target index after URL filter, starting at 0
  CDP_TARGET_ID  exact page target id after URL filter
  DESKTOP_CACHE_TTL    desktop branch cache seconds, default 30 (0=off)
  DESKTOP_CACHE_PATH   desktop branch cache file (default: system temp)
  DESKTOP_BRANCH_MAX_NODES  per-window node cap, default 1500
"""

COMMANDS = {
    "targets": (0, 0), "eval": (1, 1), "eval64": (1, 1),
    "click": (1, 1), "mouse_click": (1, 1), "text": (1, 1),
    "query": (1, 1), "wait_for": (1, 2), "resize": (1, 1),
    "screenshot": (1, 1), "hard_reload": (0, 1),
    "spy": (0, 0), "chat_catalog": (0, 0), "chat_new": (0, 0),
    "chat_send64": (1, 1), "chat_open64": (1, 1), "catalog": (0, 0),
    "find": (1, 2),
    "act": (2, 2), "watch": (0, 1), "path": (2, 2), "heal": (2, 2),
    "record": (1, 1), "replay64": (1, 1), "desktop": (0, 0),
    "desktop_find": (1, 1), "desktop_act": (1, 1),
    "desktop_set": (2, 2), "resume_swap": (1, 1), "job_search": (1, 1),
    "dwb_scan_history": (1, 1), "security_kpi_event": (1, 1),
    "log_event": (1, 1),
    "database_status": (0, 1), "database_start": (0, 1), "knowledge_station": (1, 1),
    "surface_run": (1, 1),
    "heal_image": (1, 2),
}


_LAZY_EXPORTS = {
    "ARIA_ROLES": "web_surface",
    "HEAL_IMAGE_THRESHOLD": "image_template",
    "HEAL_IMAGE_TIE_EPSILON": "image_template",
    "HEAL_JS": "web_surface",
    "HTML_ROLES": "web_surface",
    "INPUT_ROLES": "web_surface",
    "PATH_JS": "web_surface",
    "RECORD_JS": "web_surface",
    "SURFACE_JS": "web_surface",
    "SYNONYMS": "web_surface",
    "CLICK_XY_PS": "desktop_uia",
    "JOB_CARD_BUTTON": "career_job_parse",
    "JOB_FILTER_VALUES": "career_job_parse",
    "JOB_KNOWN_PLACES": "career_job_parse",
    "JOB_PHASES": "career_job_parse",
    "JOB_POSTED": "career_job_parse",
    "JOB_PROFILE_TERMS": "career_job_parse",
    "JOB_SELECTOR": "career_job_parse",
    "JOB_STAGE": "career_job_parse",
    "JOB_TITLE_CONTINUATION": "career_job_parse",
    "JOB_TITLE_KEYWORDS": "career_job_parse",
    "JOB_TITLE_PREFIX": "career_job_parse",
    "JOB_TRACKER_COUNT": "career_job_parse",
    "JOB_WORKPLACE": "career_job_parse",
    "_JobFailure": "career_job_parse",
    "_job_int": "career_job_parse",
    "_job_is_location": "career_job_parse",
    "_job_segments": "career_job_parse",
    "_job_selector_text": "career_job_parse",
    "_job_text": "career_job_parse",
    "_parse_card_button": "career_job_parse",
    "_split_title_company": "career_job_parse",
    "_strip_location": "career_job_parse",
    "DATABASE_SCHEMA_FILES": "database_oracle",
    "_DATABASE_TUNNEL": "database_oracle",
    "_DatabaseTunnel": "database_oracle",
    "_database_configured": "database_oracle",
    "_database_literal": "database_oracle",
    "_database_profile_answers": "database_oracle",
    "_database_ready": "database_oracle",
    "_database_run": "database_oracle",
    "_database_schema_dir": "database_oracle",
    "_database_service_name": "database_oracle",
    "_database_service_start": "database_oracle",
    "_database_service_state": "database_oracle",
    "_database_services": "database_oracle",
    "_database_sysdba_startup": "database_oracle",
    "_database_tables_present": "database_oracle",
    "_database_timestamp": "database_oracle",
    "_database_tracker_sql": "database_records",
    "_database_security_kpi_counts": "database_records",
    "_dwb_count": "database_records",
    "_dwb_detection_rows": "database_records",
    "_dwb_hash": "database_records",
    "_dwb_timestamp": "database_records",
    "DWB_SCAN_ACTIONS": "database_records",
    "DWB_SCAN_CATEGORIES": "database_records",
    "DWB_SCAN_SEVERITIES": "database_records",
    "DWB_SCAN_SLAS": "database_records",
    "DWB_SCAN_STATES": "database_records",
    "DWB_SCAN_STATUSES": "database_records",
    "SECURITY_KPI_EVENTS": "database_records",
    "NAVIGATION_SENSITIVE_QUERY": "navigation",
    "NAVIGATION_SLA_MS": "navigation",
    "DRAG_PS": "career_resume",
    "RESUME_DIALOG_EDIT_SELECTORS": "career_resume",
    "RESUME_DIALOG_OPEN_SELECTORS": "career_resume",
    "RESUME_DIALOG_PRESENT_SELECTORS": "career_resume",
    "RESUME_EMBEDDED_SCOPE": "career_browser",
    "RESUME_EXTERNAL_SCOPE": "career_browser",
    "RESUME_JOBS_URL": "career_browser",
    "RESUME_MAX_ATTEMPTS": "career_browser",
    "RESUME_MAX_BYTES": "career_browser",
    "_ResumeFailure": "career_resume",
    "_brave_exe": "career_browser",
    "_brave_profile_dir": "career_browser",
    "_drag_file_to": "career_resume",
    "_resume_selectors": "career_resume",
    "_validate_resume_files": "career_browser",
    "Cdp": "cdp_client",
    "DESKTOP_ACT_MAX_ATTEMPTS": "desktop_uia",
    "DESKTOP_BRANCH_MAX_NODES": "desktop_uia",
    "DESKTOP_CACHE_MAX_BYTES": "desktop_uia",
    "DESKTOP_CACHE_TTL_DEFAULT": "desktop_uia",
    "DESKTOP_MAX_DEPTH": "desktop_uia",
    "DESKTOP_MAX_FOUND": "desktop_uia",
    "DESKTOP_MAX_NODES": "desktop_uia",
    "DESKTOP_PS": "desktop_uia",
    "DESKTOP_ROLE_MAP": "desktop_uia",
    "DESKTOP_SCOPED_MAX_DEPTH": "desktop_uia",
    "_DESKTOP_BRANCH_CACHE": "desktop_uia",
    "_DesktopBranchCache": "desktop_uia",
    "_catalog_module": "desktop_uia",
    "SURFACE_ACTIONS": "windows_surface_run",
    "SURFACE_FOLDERS": "windows_surface_run",
    "SURFACE_NAME": "windows_surface_run",
    "SURFACE_PS": "windows_surface_run",
    "SURFACE_RENAME_MAX_ATTEMPTS": "windows_surface_run",
    "_read_png": "image_template",
    "_validate_query_result": "cdp_client",
    "_validate_surface_steps": "windows_surface_run",
    "_write_png": "cdp_client",
    "page_ws": "cdp_client",
    "page_targets": "cdp_client",
    "select_target": "cdp_client",
    "target_identity": "cdp_client",
    "chat_catalog": "web_surface",
    "chat_new": "web_surface",
    "chat_send": "web_surface",
    "chat_open": "web_surface",
    "CHAT_CATALOG_JS": "web_surface",
    "heal_image_act": "image_template",
    "rank_template_matches": "image_template",
}


def __getattr__(name):
    module_name = _LAZY_EXPORTS.get(name)
    if module_name is None:
        raise AttributeError(f"module {__name__!r} has no attribute {name!r}")
    import importlib
    return getattr(importlib.import_module(module_name), name)


def surface(cdp):
    import web_surface
    return web_surface.surface(cdp)


def heal_candidates(cdp, role, text):
    import web_surface
    return web_surface.heal_candidates(cdp, role, text)


def heal_image(template_path, top_n=5, screen_path=None):
    import image_template
    return image_template.heal_image(
        template_path, top_n=top_n, screen_path=screen_path)


def targets(port, timeout, url_match=""):
    import cdp_client
    return [
        cdp_client.target_identity(target, index)
        for index, target in enumerate(
            cdp_client.page_targets(port, timeout, url_match))
    ]


def _write_png(path, data_b64):
    import cdp_client
    return cdp_client._write_png(path, data_b64)


def _validate_query_result(value):
    import cdp_client
    return cdp_client._validate_query_result(value)


def _validate_surface_steps(steps):
    import windows_surface_run
    return windows_surface_run._validate_surface_steps(steps)


def surface_run(steps, runner=None):
    import windows_surface_run
    return windows_surface_run.surface_run(steps, runner=runner)


def desktop(mode, text="", runner=None, cache_path=None, value=None,
            **kwargs):
    import desktop_uia
    return desktop_uia.desktop(
        mode, text, runner=runner, cache_path=cache_path, value=value,
        **kwargs)


def _run_desktop_ps(mode, arg=""):
    import desktop_uia
    return desktop_uia._run_desktop_ps(mode, arg)


def _normalize_desktop_node(raw, stats):
    import desktop_uia
    return desktop_uia._normalize_desktop_node(raw, stats)


def _public_desktop_node(node):
    import desktop_uia
    return desktop_uia._public_desktop_node(node)


def resume_swap(files, **kwargs):
    import career_resume
    return career_resume.resume_swap(files, **kwargs)


def _resume_pdf_names(names):
    import career_browser
    return career_browser._resume_pdf_names(names)


def _resume_stop_marker(names):
    import career_browser
    return career_browser._resume_stop_marker(names)


def _launch_external_brave():
    import career_browser
    return career_browser._launch_external_brave()


def validate_job_search(payload):
    import career_job_parse
    return career_job_parse.validate_job_search(payload)


def parse_job_cards(names):
    import career_job_parse
    return career_job_parse.parse_job_cards(names)


def match_job(title, terms):
    import career_job_parse
    return career_job_parse.match_job(title, terms)


def parse_modal_stage(names):
    import career_job_parse
    return career_job_parse.parse_modal_stage(names)


def parse_tracker_counts(names):
    import career_job_parse
    return career_job_parse.parse_tracker_counts(names)


def _job_desktop_fn(runner=None):
    import career_job_desktop
    return career_job_desktop._job_desktop_fn(runner)


def validate_database_boot(payload):
    import database_oracle
    return database_oracle.validate_database_boot(payload)


def database_status():
    import database_oracle
    return database_oracle.database_status()


def knowledge_station(station, phase="collection"):
    import database_oracle
    return database_oracle.knowledge_station(station, phase)


def database_start(timeout_s=240):
    import database_oracle
    return database_oracle.database_start(timeout_s)


def _database_schema_statements():
    import database_oracle
    return database_oracle._database_schema_statements()


def _database_ensure_schema():
    import database_oracle
    return database_oracle._database_ensure_schema()


def _database_tunnel():
    import database_oracle
    return database_oracle._database_tunnel()


def _database_normalized(value):
    import database_oracle
    return database_oracle._database_normalized(value)


def sanitize_navigation_url(url):
    import navigation
    return navigation.sanitize_navigation_url(url)


def classify_navigation_url(url, surface="browser"):
    import navigation
    return navigation.classify_navigation_url(url, surface)


def navigation_sla_ms(surface, url):
    import navigation
    return navigation.navigation_sla_ms(surface, url)


def predict_navigation(events, current_url):
    import navigation
    return navigation.predict_navigation(events, current_url)


def validate_dwb_scan_history(payload):
    import database_records
    return database_records.validate_dwb_scan_history(payload)


def validate_security_kpi_event(payload):
    import database_records
    return database_records.validate_security_kpi_event(payload)


def validate_log_event(payload):
    import database_records
    return database_records.validate_log_event(payload)


def _database_application_sql(record):
    import database_records
    return database_records._database_application_sql(record)


def _database_navigation_sql(event):
    import database_records
    return database_records._database_navigation_sql(event)


def _database_dwb_scan_history_sql(payload):
    import database_records
    return database_records._database_dwb_scan_history_sql(payload)


def _database_security_kpi_sql(payload):
    import database_records
    return database_records._database_security_kpi_sql(payload)


def _database_log_event_sql(payload):
    import database_records
    return database_records._database_log_event_sql(payload)


def _database_call(action, payload):
    import database_records
    return database_records._database_call(action, payload)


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


def _target_index():
    raw = os.environ.get("CDP_TARGET_INDEX", "")
    if not raw:
        return None
    try:
        index = int(raw, 10)
    except (TypeError, ValueError):
        raise ValueError(f"CDP_TARGET_INDEX must be an integer, got {raw!r}")
    if not 0 <= index <= 1000:
        raise ValueError(f"CDP_TARGET_INDEX out of range 0-1000: {index}")
    return index


def _target_id() -> str:
    target_id = os.environ.get("CDP_TARGET_ID", "")
    if len(target_id) > 200 or "\x00" in target_id:
        raise ValueError("CDP_TARGET_ID is invalid")
    return target_id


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


def _decode_base64_json(command: str, value: str,
                        limit: int = MAX_EXPRESSION_CHARS):
    _check_text_arg(command + " argument", value, limit)
    try:
        return json.loads(base64.b64decode(
            value, validate=True).decode("utf-8"))
    except (binascii.Error, UnicodeDecodeError, ValueError) as exc:
        raise ValueError(f"{command} argument is not base64 JSON: {exc}")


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
        payload = _decode_base64_json(command, args[0])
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
        payload = _decode_base64_json(command, args[0])
        parsed["job_search"] = validate_job_search(payload)
    elif command == "dwb_scan_history":
        payload = _decode_base64_json(command, args[0])
        parsed["dwb_scan_history"] = validate_dwb_scan_history(payload)
    elif command == "security_kpi_event":
        payload = _decode_base64_json(command, args[0])
        parsed["security_kpi_event"] = validate_security_kpi_event(payload)
    elif command == "log_event":
        payload = _decode_base64_json(command, args[0])
        parsed["log_event"] = validate_log_event(payload)
    elif command == "knowledge_station":
        payload = _decode_base64_json(command, args[0])
        import database_oracle
        parsed["knowledge_station"] = database_oracle.validate_knowledge_station(payload)
    elif command in ("database_status", "database_start"):
        payload = (_decode_base64_json(command, args[0])
                   if args else {})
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
        parsed["steps"] = _decode_base64_json(
            command, args[0], MAX_EXPRESSION_CHARS * 2)
        _validate_surface_steps(parsed["steps"])
    elif command == "replay64":
        parsed["steps"] = _decode_base64_json(
            command, args[0], MAX_EXPRESSION_CHARS * 2)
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
    elif command in ("chat_send64", "chat_open64"):
        _check_text_arg(command + " argument", args[0],
                        MAX_EXPRESSION_CHARS * 2)
        try:
            parsed["text"] = base64.b64decode(
                args[0], validate=True).decode("utf-8")
        except (binascii.Error, UnicodeDecodeError) as exc:
            raise ValueError(f"{command} argument is not base64 UTF-8: {exc}")
        _check_text_arg(
            "message" if command == "chat_send64" else "chat name",
            parsed["text"], 4000 if command == "chat_send64" else 200)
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


def job_search(payload, **kwargs):
    import career_job_search
    return career_job_search.job_search(payload, **kwargs)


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
        target_index = _target_index()
        target_id = _target_id()
    except ValueError as exc:
        print(f"error: {exc}", file=sys.stderr)
        print(USAGE, end="", file=sys.stderr)
        return 2
    cdp = None
    tunnel_commands = ("spy", "chat_catalog", "chat_new", "chat_send64",
                       "chat_open64", "find", "act", "watch", "desktop",
                       "desktop_find", "desktop_act", "desktop_set",
                       "surface_run", "resume_swap", "job_search")
    tunnel_started = time.monotonic()
    try:
        if command == "targets":
            emit(targets(port, timeout, url_match))
            return 0
        if command in ("catalog", "desktop", "desktop_find",
                       "desktop_act", "desktop_set", "resume_swap",
                       "job_search", "dwb_scan_history",
                       "security_kpi_event", "log_event", "database_status",
                       "database_start", "knowledge_station", "heal_image",
                       "surface_run"):
            code = _dispatch(None, command, parsed, timeout)
        else:
            import cdp_client
            cdp = cdp_client.Cdp(
                port, timeout, url_match,
                target_id=target_id, target_index=target_index)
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


def _catalog_target(items, role, text):
    candidates = [
        item for item in items
        if item["role"] == role and item["visible"]
        and not item["disabled"] and text in item["name"].lower()
    ]
    if not candidates:
        return None
    normalized = " ".join(text.split())
    exact = [
        item for item in candidates
        if " ".join(item["name"].lower().split()) == normalized
    ]
    if exact:
        return exact[0]
    starts = [
        item for item in candidates
        if " ".join(item["name"].lower().split()).startswith(normalized)
    ]
    if starts:
        return starts[0]
    return candidates[0]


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
        result = surface(cdp)
        result["target"] = getattr(cdp, "target", None)
        emit(result)
    elif command == "chat_catalog":
        import web_surface
        result = web_surface.chat_catalog(cdp)
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "chat_new":
        import web_surface
        result = web_surface.chat_new(cdp)
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "chat_send64":
        import web_surface
        result = web_surface.chat_send(cdp, parsed["text"])
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "chat_open64":
        import web_surface
        result = web_surface.chat_open(cdp, parsed["text"])
        emit(result)
        return 0 if result.get("ok") else 1
    elif command == "catalog":
        try:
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
        emit({"role": role, "text": parsed["text"], "found": found,
              "target": getattr(cdp, "target", None)})
    elif command == "act":
        role, text = parsed["role"].lower(), parsed["text"].lower()
        before = surface(cdp)
        target = _catalog_target(before["actionable"], role, text)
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
                  "pageTarget": getattr(cdp, "target", None),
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
        import web_surface
        chain = cdp.evaluate(web_surface.PATH_JS % (
            json.dumps(web_surface.HTML_ROLES),
            json.dumps(web_surface.INPUT_ROLES),
            json.dumps(web_surface.ARIA_ROLES),
            json.dumps(role), json.dumps(text)))
        emit({"role": role, "text": parsed["text"], "path": chain})
    elif command == "heal":
        role, text = parsed["role"].lower(), parsed["text"].lower()
        candidates = heal_candidates(cdp, role, text)
        emit({"role": role, "text": parsed["text"],
              "candidates": candidates})
    elif command == "record":
        import web_surface
        emit({"record": cdp.evaluate(web_surface.RECORD_JS)})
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
            target = _catalog_target(before["actionable"], role, text)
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
    elif command == "knowledge_station":
        payload = parsed["knowledge_station"]
        result = knowledge_station(payload["station"], payload["phase"])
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
    else:
        raise SystemExit("unknown command")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
