from __future__ import annotations

import base64
import binascii
import hashlib
import json
import math
import time
import urllib.error
import urllib.request

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import MAX_SCREENSHOT_BYTES, CdpError, _cap_str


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


def page_targets(port: int, timeout: float, url_match: str = "") -> list:
    return [
        target for target in targets(port, timeout)
        if target.get("type") == "page"
        and target.get("webSocketDebuggerUrl")
        and (not url_match or url_match in str(target.get("url", "")))
    ]


def target_identity(target: dict, index: int) -> dict:
    return {
        "index": index,
        "id": _cap_str(target.get("id", ""), 200),
        "title": _cap_str(target.get("title", ""), 200),
        "type": _cap_str(target.get("type", ""), 64),
        "url": _cap_str(target.get("url", ""), 500),
    }


def select_target(candidates: list, url_match: str = "",
                  target_id: str = "", target_index=None) -> tuple:
    if target_id:
        for index, target in enumerate(candidates):
            if str(target.get("id", "")) == target_id:
                return index, target
        raise CdpError("targets", f"no page target with id {target_id!r}",
                       {"urlMatch": url_match, "targetId": target_id,
                        "available": len(candidates)})
    if target_index is not None:
        if not 0 <= target_index < len(candidates):
            raise CdpError(
                "targets",
                f"page target index {target_index} out of range",
                {"urlMatch": url_match, "targetIndex": target_index,
                 "available": len(candidates)})
        return target_index, candidates[target_index]
    if candidates:
        return 0, candidates[0]
    raise CdpError("targets",
                   f"no page target matching {url_match!r}" if url_match
                   else "no page target")


def page_ws(port: int, timeout: float, url_match: str,
            target_id: str = "", target_index=None) -> str:
    _index, target = select_target(
        page_targets(port, timeout, url_match), url_match,
        target_id, target_index)
    return target["webSocketDebuggerUrl"]


class Cdp:
    def __init__(self, port, timeout, url_match,
                 target_id="", target_index=None):
        try:
            import websocket
        except ImportError as exc:
            raise CdpError("dependency", f"websocket-client missing: {exc}")
        self._timeout_exc = getattr(websocket, "WebSocketTimeoutException",
                                    TimeoutError)
        self.timeout = timeout
        self.target = None
        try:
            index, target = select_target(
                page_targets(port, timeout, url_match), url_match,
                target_id, target_index)
            self.target = target_identity(target, index)
            self.ws = websocket.create_connection(
                target["webSocketDebuggerUrl"], timeout=timeout)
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
