from __future__ import annotations

import json
import os


MAX_OUTPUT_BYTES = 262144
MAX_SCREENSHOT_BYTES = 32 * 1024 * 1024
MAX_EXPRESSION_CHARS = 100000
MAX_SELECTOR_CHARS = 10000


def _cap_str(value: object, limit: int) -> str:
    text = value if isinstance(value, str) else str(value)
    return text if len(text) <= limit else text[:limit] + "...[truncated]"



class CdpError(Exception):

    def __init__(self, kind, message, details=None):
        super().__init__(message)
        self.kind = kind
        self.message = _cap_str(message, 2000)
        self.details = details or {}

    def as_dict(self):
        return {"kind": self.kind, "message": self.message,
                "details": self.details}



def emit(value: object) -> None:
    text = json.dumps(value, ensure_ascii=False, default=str)
    size = len(text.encode("utf-8", "replace"))
    if size > MAX_OUTPUT_BYTES:
        text = json.dumps({"truncated": True, "bytes": size,
                           "capBytes": MAX_OUTPUT_BYTES,
                           "preview": text[:4000]}, ensure_ascii=False)
    print(text)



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



def _as_list(value):
    if value is None:
        return []
    return value if isinstance(value, list) else [value]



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
