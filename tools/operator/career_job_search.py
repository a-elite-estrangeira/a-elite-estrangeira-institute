from __future__ import annotations

import json
import os
import re
import time

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from career_browser import (
    JOB_SCOPE,
    RESUME_STOP_MARKERS,
    _launch_external_brave,
    _resume_pdf_names,
    _resume_stop_marker,
)
from career_job_desktop import _job_desktop_fn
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
    match_job,
    parse_job_cards,
    parse_modal_stage,
    parse_tracker_counts,
    validate_job_search,
)
from database_oracle import _database_normalized
from database_records import _database_call
from navigation import navigation_sla_ms, sanitize_navigation_url
from operator_common import _cap_str, _migrate_legacy_file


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
