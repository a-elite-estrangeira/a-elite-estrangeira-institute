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

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import (
    MAX_EXPRESSION_CHARS,
    MAX_OUTPUT_BYTES,
    MAX_SCREENSHOT_BYTES,
    MAX_SELECTOR_CHARS,
    PHASES,
    CdpError,
    PhaseLog,
    _as_list,
    _cap_log_value,
    _cap_str,
    _migrate_legacy_file,
    emit,
)
from career_browser import JOB_SCOPE, RESUME_STOP_MARKERS
from career_job_parse import (
    JOB_APPLY_MAX_ATTEMPTS,
    JOB_APPLY_MAX_STEPS,
    JOB_CHROME,
    JOB_CONFIRMATIONS,
    JOB_FILTER_CHIPS,
    JOB_FILTER_LABELS,
    JOB_MAX_ATTEMPTS,
    JOB_QUESTION,
    JOB_RESULTS_COUNT,
    _JobFailure,
    _job_segments,
    _job_selector_text,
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
  DESKTOP_CACHE_TTL    desktop branch cache seconds, default 30 (0=off)
  DESKTOP_CACHE_PATH   desktop branch cache file (default: system temp)
  DESKTOP_BRANCH_MAX_NODES  per-window node cap, default 1500
"""

COMMANDS = {
    "targets": (0, 0), "eval": (1, 1), "eval64": (1, 1),
    "click": (1, 1), "mouse_click": (1, 1), "text": (1, 1),
    "query": (1, 1), "wait_for": (1, 2), "resize": (1, 1),
    "screenshot": (1, 1), "hard_reload": (0, 1),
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
    "RESUME_SCOPE": "career_browser",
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
    "JOB_RAW_ROLE": "desktop_uia",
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


def targets(port, timeout):
    import cdp_client
    return cdp_client.targets(port, timeout)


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
            import cdp_client
            cdp = cdp_client.Cdp(port, timeout, url_match)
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
    else:
        raise SystemExit("unknown command")

    return 0


if __name__ == "__main__":
    raise SystemExit(main())
