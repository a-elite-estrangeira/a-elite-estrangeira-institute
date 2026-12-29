from __future__ import annotations

import json
import re
import time

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from career_browser import JOB_SCOPE
from career_job_parse import (
    JOB_APPLY_MAX_ATTEMPTS,
    JOB_APPLY_MAX_STEPS,
    _JobFailure,
    _job_selector_text,
    parse_modal_stage,
)
from database_oracle import _database_normalized
from operator_common import _migrate_legacy_file


def apply_one(job, ctx):
    act_selector = ctx["act_selector"]
    button_selectors = ctx["button_selectors"]
    checked_of = ctx["checked_of"]
    clock = ctx["clock"]
    close_modal = ctx["close_modal"]
    config = ctx["config"]
    confirmation_in = ctx["confirmation_in"]
    database_record = ctx["database_record"]
    desktop_fn = ctx["desktop_fn"]
    elapsed_ms = ctx["elapsed_ms"]
    emit_event = ctx["emit_event"]
    ensure_filtered = ctx["ensure_filtered"]
    first_selector = ctx["first_selector"]
    invalidate_finds = ctx["invalidate_finds"]
    jobs = ctx["jobs"]
    modal_controls = ctx["modal_controls"]
    modal_names = ctx["modal_names"]
    modal_open = ctx["modal_open"]
    most_recent_resume = ctx["most_recent_resume"]
    poll_interval = ctx["poll_interval"]
    question_in = ctx["question_in"]
    questions_in = ctx["questions_in"]
    recoveries = ctx["recoveries"]
    registry_path = ctx["registry_path"]
    sleep = ctx["sleep"]
    try_act_first = ctx["try_act_first"]
    wait_timeout = ctx["wait_timeout"]
    wall_clock = ctx["wall_clock"]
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
