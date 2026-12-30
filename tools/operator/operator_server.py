#!/usr/bin/env python3
from __future__ import annotations
import base64
import json
import os
import subprocess
import sys
import threading
from pathlib import Path

BASE_DIR = Path(__file__).resolve().parent
HELPER = os.environ.get("AGENT_HELPER") or str(BASE_DIR / "agent.py")
CDP_HELPER = os.environ.get("ILLUMINATI_CDP_HELPER") or str(BASE_DIR / "cdp.py")
CDP_PYTHON = (os.environ.get("ILLUMINATI_CDP_PYTHON")
              or (sys.executable if os.name == "nt" else "python"))
try:
    TIMEOUT = float(os.environ.get("AGENT_TIMEOUT", "150"))
    if TIMEOUT <= 0:
        TIMEOUT = 150.0
except ValueError:
    TIMEOUT = 150.0

_STR = {"type": "string"}
_INT = {"type": "integer"}
_NUM = {"type": "number"}
_BOOL = {"type": "boolean"}


def _agent_schema(properties, required=()):
    return {"type": "object", "properties": properties,
            "required": list(required), "additionalProperties": True}


def _cdp_schema(properties, required=()):
    return {"type": "object", "properties": properties,
            "required": list(required), "additionalProperties": False}


_PATH = {"path": _STR}
TOOL_SCHEMAS = {
    "read_file": _agent_schema(dict(_PATH), ["path"]),
    "write_file": _agent_schema({"path": _STR, "content": _STR},
                                ["path", "content"]),
    "edit_file": _agent_schema(
        {"path": _STR, "old_text": _STR, "new_text": _STR,
         "old": _STR, "new": _STR}, ["path"]),
    "list_directory": _agent_schema(dict(_PATH), ["path"]),
    "create_directory": _agent_schema(dict(_PATH), ["path"]),
    "move_file": _agent_schema(
        {"source": _STR, "destination": _STR, "src": _STR, "dst": _STR,
         "path": _STR, "new_path": _STR}),
    "delete_path": _agent_schema(dict(_PATH), ["path"]),
    "search_files": _agent_schema(
        {"path": _STR, "pattern": _STR, "query": _STR, "glob": _STR}),
    "get_file_info": _agent_schema(dict(_PATH), ["path"]),
    "execute_command": _agent_schema({"command": _STR, "cwd": _STR},
                                     ["command"]),
    "list_processes": _agent_schema({"name": _STR, "filter": _STR}),
    "kill_process": _agent_schema({"pid": _INT, "name": _STR}),
    "clean_temp": _agent_schema({"path": _STR, "older_than_days": _NUM}),
    "index_files": _agent_schema({"path": _STR, "root": _STR}),
    "search_index": _agent_schema({"query": _STR, "pattern": _STR},
                                  ["query"]),
    "verify_audit": _agent_schema(dict(_PATH)),
    "capture_baseline": _agent_schema({"path": _STR, "name": _STR}),
    "check_baseline": _agent_schema({"path": _STR, "name": _STR}),
    "sniff_log": _agent_schema({"path": _STR, "lines": _INT,
                                "tail": _INT}),
    "screenshot": _agent_schema({"path": _STR, "window": _STR}),
    "ui_elements": _agent_schema({"window": _STR, "title": _STR}),
    "click": _agent_schema({"x": _NUM, "y": _NUM, "button": _STR,
                            "double": _BOOL}),
    "type_text": _agent_schema({"text": _STR}, ["text"]),
    "press_key": _agent_schema({"key": _STR, "keys": _STR}, ["key"]),
    "find_template": _agent_schema(
        {"path": _STR, "template": _STR, "image": _STR,
         "threshold": _NUM}),
    "cdp_targets": _cdp_schema(
        {"port": _INT, "url_match": _STR}),
    "cdp_eval": _cdp_schema({"expression": _STR}, ["expression"]),
    "cdp_click": _cdp_schema({"selector": _STR}, ["selector"]),
    "cdp_text": _cdp_schema({"selector": _STR}, ["selector"]),
    "cdp_screenshot": _cdp_schema({"path": _STR}, ["path"]),
    "cdp_query": _cdp_schema({"selector": _STR}, ["selector"]),
    "cdp_mouse_click": _cdp_schema({"selector": _STR}, ["selector"]),
    "cdp_wait_for": _cdp_schema({"selector": _STR}, ["selector"]),
    "cdp_spy": _cdp_schema({}),
    "cdp_chat_catalog": _cdp_schema(
        {"port": _INT, "url_match": _STR,
         "target_index": _INT, "target_id": _STR}),
    "cdp_chat_new": _cdp_schema(
        {"port": _INT, "url_match": _STR,
         "target_index": _INT, "target_id": _STR}),
    "cdp_chat_send": _cdp_schema(
        {"message": _STR, "port": _INT, "url_match": _STR,
         "target_index": _INT, "target_id": _STR}, ["message"]),
    "cdp_chat_open": _cdp_schema(
        {"name": _STR, "port": _INT, "url_match": _STR,
         "target_index": _INT, "target_id": _STR}, ["name"]),
    "cdp_catalog": _cdp_schema({}),
    "cdp_find": _cdp_schema({"role": _STR, "text": _STR}, ["role"]),
    "cdp_act": _cdp_schema({"role": _STR, "text": _STR}, ["role", "text"]),
    "cdp_watch": _cdp_schema({"seconds": _NUM}),
    "cdp_path": _cdp_schema({"role": _STR, "text": _STR}, ["role", "text"]),
    "cdp_heal": _cdp_schema({"role": _STR, "text": _STR}, ["role", "text"]),
    "cdp_record": _cdp_schema({"seconds": _NUM}, ["seconds"]),
    "cdp_replay": _cdp_schema({"steps": {"type": "array"}}, ["steps"]),
    "cdp_desktop": _cdp_schema({}),
    "cdp_desktop_find": _cdp_schema({"text": _STR}, ["text"]),
    "cdp_desktop_act": _cdp_schema({"text": _STR}, ["text"]),
    "cdp_desktop_set": _cdp_schema(
        {"text": _STR, "value": _STR}, ["text", "value"]),
    "cdp_resume_swap": _cdp_schema(
        {"files": {"type": "array"}}, ["files"]),
    "cdp_job_search": _cdp_schema(
        {"query": _STR, "location": _STR,
         "filters": {"type": "object"}, "limit": _INT,
         "terms": {"type": "array"}, "phase": _STR,
         "apply": _BOOL, "max_applications": _INT}, ["query"]),
    "cdp_heal_image": _cdp_schema(
        {"path": _STR, "top_n": _INT}, ["path"]),
    "cdp_surface_run": _cdp_schema({"steps": {"type": "array"}}, ["steps"]),
}
TOOLS = list(TOOL_SCHEMAS)
CDP_ARG = {"eval": "expression", "screenshot": "path",
           "find": "role", "act": "role", "path": "role",
           "heal": "role", "desktop_find": "text",
           "desktop_act": "text", "desktop_set": "text",
           "heal_image": "path"}


def _error(mid: object, code: int, message: str) -> dict:
    return {"jsonrpc": "2.0", "id": mid,
            "error": {"code": code, "message": message}}


def _result(mid: object, result: object) -> dict:
    return {"jsonrpc": "2.0", "id": mid, "result": result}


def _type_ok(value: object, schema: dict) -> bool:
    kind = schema.get("type")
    if kind == "string":
        return isinstance(value, str)
    if kind == "integer":
        return isinstance(value, int) and not isinstance(value, bool)
    if kind == "number":
        return (isinstance(value, (int, float))
                and not isinstance(value, bool))
    if kind == "boolean":
        return isinstance(value, bool)
    if kind == "array":
        return isinstance(value, list)
    return True


def validate_arguments(name: str, arguments: dict) -> str | None:
    schema = TOOL_SCHEMAS[name]
    properties = schema["properties"]
    for key in schema["required"]:
        if key not in arguments:
            return "missing required argument: " + key
    if name.startswith("cdp_"):
        for key in arguments:
            if key not in properties:
                return "unexpected argument: " + str(key)
    for key, value in arguments.items():
        if key in properties and not _type_ok(value, properties[key]):
            return ("argument %s must be %s"
                    % (key, properties[key]["type"]))
    if name.startswith("cdp_"):
        for key in schema["required"]:
            if key == "value":
                continue
            if isinstance(arguments[key], str) \
                    and not arguments[key].strip():
                return "argument %s must not be empty" % key
    if name == "cdp_resume_swap":
        files = arguments.get("files")
        if not isinstance(files, list) or not 1 <= len(files) <= 8 \
                or not all(isinstance(item, str) and item.strip()
                           for item in files):
            return "argument files must be a list of 1-8 file paths"
    if name == "cdp_job_search":
        if "limit" in arguments and not 1 <= arguments["limit"] <= 50:
            return "argument limit must be in range 1-50"
        if "max_applications" in arguments \
                and not 1 <= arguments["max_applications"] <= 10:
            return "argument max_applications must be in range 1-10"
        if "phase" in arguments and arguments["phase"] not in (
                "all", "configure_filters", "search", "collect", "apply"):
            return "argument phase not allowed"
        if "filters" in arguments \
                and not isinstance(arguments["filters"], dict):
            return "argument filters must be object"
        if "terms" in arguments and (
                not isinstance(arguments["terms"], list)
                or not all(isinstance(item, str)
                           for item in arguments["terms"])):
            return "argument terms must be a list of strings"
    if name in ("cdp_targets", "cdp_chat_catalog", "cdp_chat_new",
                "cdp_chat_send", "cdp_chat_open"):
        if "port" in arguments and not 1 <= arguments["port"] <= 65535:
            return "argument port must be in range 1-65535"
        if "url_match" in arguments and len(arguments["url_match"]) > 500:
            return "argument url_match longer than 500 chars"
    if name in ("cdp_chat_catalog", "cdp_chat_new",
                "cdp_chat_send", "cdp_chat_open"):
        if "target_index" in arguments and not \
                0 <= arguments["target_index"] <= 1000:
            return "argument target_index must be in range 0-1000"
        if "target_id" in arguments and len(arguments["target_id"]) > 200:
            return "argument target_id longer than 200 chars"
    if name == "cdp_chat_send" and len(arguments["message"]) > 4000:
        return "argument message longer than 4000 chars"
    if name == "cdp_chat_open" and len(arguments["name"]) > 200:
        return "argument name longer than 200 chars"
    if name == "cdp_heal_image" and "top_n" in arguments:
        if not 1 <= arguments["top_n"] <= 20:
            return "argument top_n must be in range 1-20"
    return None


def call_agent(tool: str, arguments: dict) -> dict:
    try:
        proc = subprocess.run(
            [sys.executable, HELPER, "POST", "/" + tool],
            input=json.dumps(arguments or {}, ensure_ascii=False),
            capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=TIMEOUT,
        )
    except subprocess.TimeoutExpired:
        return ("helper timed out after %ss calling %s"
                % (TIMEOUT, tool)), True
    except OSError as exc:
        return "helper failed to start: %s" % exc, True
    text = (proc.stdout or "").strip() or (proc.stderr or "").strip()
    if proc.returncode != 0:
        return text or ("helper exited with code %s" % proc.returncode), True
    if not text:
        return "helper returned no output", True
    try:
        payload = json.loads(text)
    except ValueError:
        return text, False
    if isinstance(payload, dict):
        if payload.get("ok") is False:
            return text, True
        exit_code = payload.get("exit_code")
        if isinstance(exit_code, int) and exit_code != 0:
            return text, True
    return text, False


def _ps_quote(value: str) -> str:
    return "'" + str(value).replace("'", "''") + "'"


def build_cdp_command(sub: str, arg: str = "", extra: str = "",
                      env: dict | None = None) -> str:
    parts = ["&", _ps_quote(CDP_PYTHON), _ps_quote(CDP_HELPER),
             _ps_quote(sub)]
    if sub == "eval":
        parts[3] = _ps_quote("eval64")
        parts.append(_ps_quote(
            base64.b64encode(arg.encode("utf-8")).decode("ascii")))
    elif arg:
        parts.append(_ps_quote(arg))
    if extra or sub == "desktop_set":
        parts.append(_ps_quote(extra))
    assignments = [
        "$env:%s=%s" % (name, _ps_quote(value))
        for name, value in (env or {}).items()
    ]
    return "; ".join(assignments + [" ".join(parts)])


def handle(message: dict) -> dict | None:
    if not isinstance(message, dict):
        return _error(None, -32600, "invalid request: not an object")
    if "id" not in message:
        return None
    mid = message["id"]
    if isinstance(mid, bool) or not isinstance(mid, (str, int, float,
                                                     type(None))):
        return _error(None, -32600, "invalid request: bad id")
    if message.get("jsonrpc", "2.0") != "2.0":
        return _error(mid, -32600, "invalid request: jsonrpc must be 2.0")
    method = message.get("method")
    if not isinstance(method, str) or not method:
        return _error(mid, -32600, "invalid request: method required")
    params = message.get("params", {})
    if not isinstance(params, dict):
        return _error(mid, -32602, "invalid params: must be an object")
    if method == "initialize":
        return _result(mid, {
            "protocolVersion": "2024-11-05",
            "capabilities": {"tools": {}},
            "serverInfo": {"name": "windows-agent",
                           "version": "0.1.0"}})
    if method == "ping":
        return _result(mid, {})
    if method == "tools/list":
        return _result(mid, {"tools": [
            {"name": name,
             "description": "Windows Agent tool " + name,
             "inputSchema": TOOL_SCHEMAS[name]}
            for name in TOOLS]})
    if method == "tools/call":
        name = params.get("name")
        if not isinstance(name, str) or not name:
            return _error(mid, -32602, "invalid params: name required")
        if name not in TOOL_SCHEMAS:
            return _error(mid, -32602, "unknown tool " + name)
        arguments = params.get("arguments", {})
        if not isinstance(arguments, dict):
            return _error(mid, -32602,
                          "invalid params: arguments must be an object")
        problem = validate_arguments(name, arguments)
        if problem:
            return _error(mid, -32602, "invalid params: " + problem)
        if name.startswith("cdp_"):
            sub = name[4:]
            arg = arguments.get(CDP_ARG.get(sub, "selector"), "")
            extra = ""
            if sub == "surface_run":
                arg = base64.b64encode(json.dumps(
                    arguments.get("steps", [])).encode("utf-8")
                ).decode("ascii")
            elif sub == "replay":
                sub = "replay64"
                arg = base64.b64encode(json.dumps(
                    arguments.get("steps", [])).encode("utf-8")
                ).decode("ascii")
            elif sub == "resume_swap":
                arg = base64.b64encode(json.dumps(
                    {"files": arguments.get("files", [])}).encode("utf-8")
                ).decode("ascii")
            elif sub == "job_search":
                arg = base64.b64encode(json.dumps(
                    arguments).encode("utf-8")).decode("ascii")
            elif sub == "desktop_set":
                extra = arguments.get("value", "")
            elif sub in ("find", "act", "path", "heal"):
                extra = arguments.get("text", "")
            elif sub == "heal_image" and arguments.get("top_n") is not None:
                extra = str(arguments["top_n"])
            elif sub in ("watch", "record") and arguments.get("seconds") is not None:
                arg = str(arguments["seconds"])
            elif sub == "chat_send":
                sub = "chat_send64"
                arg = base64.b64encode(
                    arguments["message"].encode("utf-8")).decode("ascii")
            elif sub == "chat_open":
                sub = "chat_open64"
                arg = base64.b64encode(
                    arguments["name"].encode("utf-8")).decode("ascii")
            env = {}
            if sub in ("targets", "chat_catalog", "chat_new",
                       "chat_send", "chat_open"):
                if arguments.get("port") is not None:
                    env["CDP_PORT"] = str(arguments["port"])
                if arguments.get("url_match"):
                    env["CDP_URL_MATCH"] = arguments["url_match"]
            if sub in ("chat_catalog", "chat_new",
                       "chat_send", "chat_open"):
                if arguments.get("target_index") is not None:
                    env["CDP_TARGET_INDEX"] = str(arguments["target_index"])
                if arguments.get("target_id"):
                    env["CDP_TARGET_ID"] = arguments["target_id"]
            command = build_cdp_command(sub, arg, extra, env)
            text, is_error = call_agent("execute_command",
                                        {"command": command})
        else:
            text, is_error = call_agent(name, arguments)
        return _result(mid, {
            "content": [{"type": "text", "text": text}],
            "isError": is_error})
    return _error(mid, -32601, "method not found")


_SEND_LOCK = threading.Lock()


def _send(response: dict) -> None:
    data = json.dumps(response, ensure_ascii=False).encode("utf-8")
    with _SEND_LOCK:
        sys.stdout.buffer.write(data + b"\n")
        sys.stdout.buffer.flush()


def main() -> None:
    for raw in sys.stdin.buffer:
        raw = raw.strip()
        if not raw:
            continue
        try:
            line = raw.decode("utf-8")
        except UnicodeDecodeError:
            _send(_error(None, -32700, "parse error: invalid UTF-8"))
            continue
        try:
            message = json.loads(line)
        except ValueError:
            _send(_error(None, -32700, "parse error"))
            continue
        def dispatch(msg=message):
            try:
                response = handle(msg)
            except Exception as exc:
                mid = msg.get("id") if isinstance(msg, dict) else None
                response = _error(mid, -32603, "internal error: %s" % exc)
            if response is not None:
                try:
                    _send(response)
                except BrokenPipeError:
                    pass

        if isinstance(message, dict) and message.get("method") == "tools/call":
            threading.Thread(target=dispatch, daemon=True).start()
        else:
            dispatch()


if __name__ == "__main__":
    main()
