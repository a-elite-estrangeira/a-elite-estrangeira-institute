from __future__ import annotations

import json
import re

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import _cap_str


RESUME_EXTERNAL_SCOPE = "//form[name*='LinkedIn - Brave']"
RESUME_EMBEDDED_SCOPE = "//form[name='A Elite Estrangeira']"
RESUME_SCOPE = RESUME_EXTERNAL_SCOPE
RESUME_MAX_BYTES = 2 * 1024 * 1024
RESUME_STOP_MARKERS = ("checkpoint", "sign in", "log in")
RESUME_MAX_ATTEMPTS = 3
RESUME_JOBS_URL = "https://www.linkedin.com/jobs/"

JOB_SCOPE = RESUME_EXTERNAL_SCOPE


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
