from __future__ import annotations

import json
import time

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from career_job_parse import JOB_SELECTOR
from desktop_uia import (
    _normalize_desktop_node,
    _public_desktop_node,
    _run_desktop_ps,
)
from operator_common import _as_list, _cap_str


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
