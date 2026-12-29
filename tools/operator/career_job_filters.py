from __future__ import annotations

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from career_browser import JOB_SCOPE
from career_job_parse import (
    JOB_FILTER_CHIPS,
    JOB_FILTER_LABELS,
    _JobFailure,
)


def configure_filters_ring(ctx):
    act_selector = ctx["act_selector"]
    button_selectors = ctx["button_selectors"]
    check_stop = ctx["check_stop"]
    checked_of = ctx["checked_of"]
    clock = ctx["clock"]
    config = ctx["config"]
    emit_ring = ctx["emit_ring"]
    ensure_jobs = ctx["ensure_jobs"]
    fill_search = ctx["fill_search"]
    first_selector = ctx["first_selector"]
    jobs_link_selectors = ctx["jobs_link_selectors"]
    max_attempts = ctx["max_attempts"]
    poll_interval = ctx["poll_interval"]
    query_box_selectors = ctx["query_box_selectors"]
    read_state = ctx["read_state"]
    recoveries = ctx["recoveries"]
    results_count = ctx["results_count"]
    sleep = ctx["sleep"]
    try_act_first = ctx["try_act_first"]
    wait_results = ctx["wait_results"]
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
