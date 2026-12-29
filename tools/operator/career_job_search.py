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
from career_job_apply import apply_one as _apply_one
from career_job_desktop import _job_desktop_fn
from career_job_filters import (
    configure_filters_ring as _configure_filters_ring,
)
from career_job_parse import (
    JOB_CHROME,
    JOB_CONFIRMATIONS,
    JOB_MAX_ATTEMPTS,
    JOB_QUESTION,
    JOB_RESULTS_COUNT,
    _JobFailure,
    _job_segments,
    match_job,
    parse_job_cards,
    parse_modal_stage,
    parse_tracker_counts,
    validate_job_search,
)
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
        return _configure_filters_ring({
            "act_selector": act_selector,
            "button_selectors": button_selectors,
            "check_stop": check_stop,
            "checked_of": checked_of,
            "clock": clock,
            "config": config,
            "emit_ring": emit_ring,
            "ensure_jobs": ensure_jobs,
            "fill_search": fill_search,
            "first_selector": first_selector,
            "jobs_link_selectors": jobs_link_selectors,
            "max_attempts": max_attempts,
            "poll_interval": poll_interval,
            "query_box_selectors": query_box_selectors,
            "read_state": read_state,
            "recoveries": recoveries,
            "results_count": results_count,
            "sleep": sleep,
            "try_act_first": try_act_first,
            "wait_results": wait_results})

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
        return _apply_one(job, {
            "act_selector": act_selector,
            "button_selectors": button_selectors,
            "checked_of": checked_of,
            "clock": clock,
            "close_modal": close_modal,
            "config": config,
            "confirmation_in": confirmation_in,
            "database_record": database_record,
            "desktop_fn": desktop_fn,
            "elapsed_ms": elapsed_ms,
            "emit_event": emit_event,
            "ensure_filtered": ensure_filtered,
            "first_selector": first_selector,
            "invalidate_finds": invalidate_finds,
            "jobs": jobs,
            "modal_controls": modal_controls,
            "modal_names": modal_names,
            "modal_open": modal_open,
            "most_recent_resume": most_recent_resume,
            "poll_interval": poll_interval,
            "question_in": question_in,
            "questions_in": questions_in,
            "recoveries": recoveries,
            "registry_path": registry_path,
            "sleep": sleep,
            "try_act_first": try_act_first,
            "wait_timeout": wait_timeout,
            "wall_clock": wall_clock})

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
