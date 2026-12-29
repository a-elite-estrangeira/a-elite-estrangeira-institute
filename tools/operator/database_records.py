from __future__ import annotations

import hashlib
import json
import re

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from database_oracle import (
    _database_literal,
    _database_normalized,
    _database_profile_answers,
    _database_run,
    _database_timestamp,
)
from navigation import classify_navigation_url, navigation_sla_ms


def _database_application_sql(record):
    title = _database_literal(record.get("title"), 300)
    title_norm = _database_literal(
        _database_normalized(record.get("title")), 300)
    company = _database_literal(record.get("company"), 300)
    company_norm = _database_literal(
        _database_normalized(record.get("company")), 300)
    location = _database_literal(record.get("location"), 300)
    status = _database_literal(record.get("status") or "skipped", 60)
    resume = _database_literal(record.get("resume_used"), 300)
    verified = 1 if record.get("verified") else 0
    attempts = int(record.get("attempts") or 0)
    submitted = (_database_timestamp(record.get("submitted_at"))
                 if record.get("submitted_at") else "NULL")
    lines = [
        "DECLARE",
        "  v_posting NUMBER;",
        "  v_application NUMBER;",
        "  v_question NUMBER;",
        "  v_profile NUMBER;",
        "BEGIN",
        "  MERGE INTO job_posting p USING (SELECT 1 AS one FROM dual) s",
        f"    ON (p.company_normalized = {company_norm}",
        f"        AND p.title_normalized = {title_norm}",
        f"        AND NVL(p.location, '') = NVL({location}, ''))",
        "  WHEN MATCHED THEN UPDATE SET",
        f"    p.title = {title}, p.company = {company},",
        "    p.last_seen_at = SYSTIMESTAMP",
        "  WHEN NOT MATCHED THEN INSERT",
        "    (title, title_normalized, company, company_normalized,",
        "     location)",
        f"    VALUES ({title}, {title_norm}, {company}, "
        f"{company_norm}, {location});",
        "  SELECT job_posting_id INTO v_posting FROM job_posting",
        f"   WHERE company_normalized = {company_norm}",
        f"     AND title_normalized = {title_norm}",
        f"     AND NVL(location, '') = NVL({location}, '');",
        "  MERGE INTO job_application a USING (SELECT 1 AS one FROM dual) s",
        "    ON (a.job_posting_id = v_posting)",
        "  WHEN MATCHED THEN UPDATE SET",
        f"    a.status = {status}, a.resume_used = {resume},",
        f"    a.verified = {verified}, a.attempts = {attempts},",
        f"    a.submitted_at = {submitted},",
        "    a.updated_at = SYSTIMESTAMP",
        "  WHEN NOT MATCHED THEN INSERT",
        "    (job_posting_id, status, resume_used, verified, attempts,",
        "     submitted_at)",
        f"    VALUES (v_posting, {status}, {resume}, {verified}, "
        f"{attempts}, {submitted});",
        "  SELECT job_application_id INTO v_application",
        "    FROM job_application WHERE job_posting_id = v_posting;",
        "  DELETE FROM application_stage_event",
        "   WHERE job_application_id = v_application;",
    ]
    for stage in record.get("stages") or []:
        if not isinstance(stage, dict):
            continue
        controls = json.dumps(stage.get("controls") or [],
                              ensure_ascii=False)
        lines.extend([
            "  INSERT INTO application_stage_event",
            "    (job_application_id, stage, stage_total, label, status,",
            "     controls_json, occurred_at)",
            f"  VALUES (v_application, {int(stage.get('stage') or 0)}, "
            f"{int(stage.get('stage_total') or 0)}, "
            f"{_database_literal(stage.get('label'), 200)}, "
            f"{_database_literal(stage.get('status') or 'in_progress', 60)}, "
            f"JSON({_database_literal(controls, 4000)}), "
            f"{_database_timestamp(stage.get('at'))});",
        ])
    for detail in record.get("answers_detail") or []:
        if not isinstance(detail, dict):
            continue
        question = _database_literal(detail.get("question"), 500)
        question_norm = _database_literal(
            _database_normalized(detail.get("question")), 500)
        question_type = _database_literal(
            detail.get("question_type") or "question", 60)
        skill = _database_literal(detail.get("skill"), 80)
        answer = _database_literal(detail.get("answer"), 500)
        basis = _database_literal(detail.get("basis"), 1000)
        lines.extend([
            "  MERGE INTO application_question q",
            "    USING (SELECT 1 AS one FROM dual) s",
            f"    ON (q.question_normalized = {question_norm})",
            "  WHEN MATCHED THEN UPDATE SET",
            f"    q.question_text = {question},",
            f"    q.question_type = {question_type}, q.skill = {skill}",
            "  WHEN NOT MATCHED THEN INSERT",
            "    (question_text, question_normalized, question_type, skill)",
            f"    VALUES ({question}, {question_norm}, "
            f"{question_type}, {skill});",
            "  SELECT application_question_id INTO v_question",
            "    FROM application_question",
            f"   WHERE question_normalized = {question_norm};",
            "  v_profile := NULL;",
            "  SELECT MAX(profile_answer_id) INTO v_profile",
            "    FROM profile_answer",
            "   WHERE valid_to IS NULL",
            f"     AND question_type = {question_type}",
            f"     AND NVL(skill, '') = NVL({skill}, '');",
            "  MERGE INTO application_answer a",
            "    USING (SELECT 1 AS one FROM dual) s",
            "    ON (a.job_application_id = v_application",
            "        AND a.application_question_id = v_question)",
            "  WHEN MATCHED THEN UPDATE SET",
            "    a.profile_answer_id = v_profile,",
            f"    a.answer_text = {answer}, a.basis = {basis},",
            "    a.answered_at = SYSTIMESTAMP",
            "  WHEN NOT MATCHED THEN INSERT",
            "    (job_application_id, application_question_id,",
            "     profile_answer_id, answer_text, basis, answered_at)",
            f"    VALUES (v_application, v_question, v_profile, "
            f"{answer}, {basis}, SYSTIMESTAMP);",
        ])
    lines.extend([
        "  COMMIT;",
        "END;",
        "/",
        "SELECT 'DATABASE_OK' FROM dual;",
    ])
    return "\n".join(lines)


def _database_tracker_sql(counts):
    return (
        "INSERT INTO tracker_snapshot "
        "(saved_count, in_progress_count, applied_count, interview_count) "
        f"VALUES ({int(counts.get('saved') or 0)}, "
        f"{int(counts.get('in_progress') or 0)}, "
        f"{int(counts.get('applied') or 0)}, "
        f"{int(counts.get('interview') or 0)});\n"
        "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")


def _database_navigation_sql(event):
    surface = str(event.get("surface") or "browser")[:60]
    identified = classify_navigation_url(event.get("url"), surface)
    if not identified:
        return None
    url = identified["url_sanitized"]
    duration = int(event.get("duration_ms") or 0)
    sla = int(event.get("sla_ms")
              or navigation_sla_ms(surface, url))
    url_hash = hashlib.sha256(url.encode("utf-8")).hexdigest()
    signals = json.dumps(identified["signals"], ensure_ascii=False)
    alert = ""
    if identified["risk_score"] >= 45 or duration > sla:
        severity = identified["risk_level"] if duration <= sla else "high"
        message = (
            f"{identified['category']} risk {identified['risk_score']} "
            f"duration {duration}ms sla {sla}ms")
        alert = (
            "  INSERT INTO dwb_alert "
            "(navigation_event_id, severity, category, message) VALUES ("
            f"v_event, {_database_literal(severity, 30)}, "
            f"{_database_literal(identified['category'], 60)}, "
            f"{_database_literal(message, 500)});\n")
    return (
        "DECLARE\n  v_event NUMBER;\nBEGIN\n"
        "  INSERT INTO navigation_event "
        "(surface, url_sanitized, url_hash, host, path, category, "
        "risk_score, risk_level, signals_json, duration_ms, sla_ms, "
        "sla_met, status, source) VALUES ("
        f"{_database_literal(surface, 60)}, "
        f"{_database_literal(url, 1000)}, "
        f"{_database_literal(url_hash, 64)}, "
        f"{_database_literal(identified['host'], 255)}, "
        f"{_database_literal(identified['path'], 1000)}, "
        f"{_database_literal(identified['category'], 60)}, "
        f"{identified['risk_score']}, "
        f"{_database_literal(identified['risk_level'], 30)}, "
        f"JSON({_database_literal(signals, 1000)}), "
        f"{duration}, {sla}, {1 if duration <= sla else 0}, "
        f"{_database_literal(event.get('status') or 'observed', 60)}, "
        f"{_database_literal(event.get('source') or 'operator', 60)})"
        " RETURNING navigation_event_id INTO v_event;\n"
        + alert +
        "  COMMIT;\nEND;\n/\n"
        "SELECT 'DATABASE_OK' FROM dual;")


DWB_SCAN_CATEGORIES = {
    "cookies", "passwords", "autofill", "information", "domain_detect",
    "google_accounts", "notice", "history", "logins", "other_log",
}
DWB_SCAN_SEVERITIES = {"critical", "high", "medium", "low"}
DWB_SCAN_SLAS = {"15 min", "1 h", "4 h", "24 h"}
DWB_SCAN_ACTIONS = {"revoke session", "force reset", "notify owner", "record"}
DWB_SCAN_STATES = {
    "observed", "validated", "correlated", "notified",
    "revocation_requested", "revoked", "swept", "eradicated",
    "monitored_for_recurrence",
}
DWB_SCAN_STATUSES = {"PENDING_REVOCATION", "REVOKED", "CLOSED"}


def _dwb_count(payload, name, high=2000000000):
    value = payload.get(name, 0)
    if not isinstance(value, int) or isinstance(value, bool) \
            or not 0 <= value <= high:
        raise ValueError(f"dwb_scan_history {name} must be an integer 0-{high}")
    return value


def _dwb_hash(payload, name, required=False):
    value = payload.get(name)
    if value is None and not required:
        return None
    if not isinstance(value, str) or not re.fullmatch(r"[a-f0-9]{64}", value):
        raise ValueError(f"dwb_scan_history {name} must be a sha256 hex hash")
    return value


def _dwb_timestamp(payload, name):
    value = payload.get(name)
    if value is None:
        return None
    if not isinstance(value, str) or not re.match(
            r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}", value):
        raise ValueError(f"dwb_scan_history {name} must be an ISO timestamp")
    return value[:32]


def _dwb_detection_rows(payload, full):
    rows = payload.get("detections")
    if not isinstance(rows, list) or len(rows) > 32:
        raise ValueError("dwb_scan_history detections must be a list of at most 32")
    cleaned = []
    for row in rows:
        if not isinstance(row, dict):
            raise ValueError("dwb_scan_history detection must be an object")
        category = row.get("category")
        if category not in DWB_SCAN_CATEGORIES:
            raise ValueError("dwb_scan_history category not allowed")
        state = row.get("state", "observed")
        status = row.get("status", "PENDING_REVOCATION")
        if state not in DWB_SCAN_STATES or status not in DWB_SCAN_STATUSES:
            raise ValueError("dwb_scan_history state/status not allowed")
        item = {"category": category, "state": state, "status": status,
                "acknowledged_at": _dwb_timestamp(row, "acknowledged_at")}
        if full:
            if row.get("severity") not in DWB_SCAN_SEVERITIES \
                    or row.get("sla") not in DWB_SCAN_SLAS \
                    or row.get("action") not in DWB_SCAN_ACTIONS:
                raise ValueError("dwb_scan_history severity/sla/action not allowed")
            item.update({
                "severity": row["severity"], "sla": row["sla"],
                "action": row["action"],
                "files_count": _dwb_count(row, "files_count", 10000000),
                "lines_count": _dwb_count(row, "lines_count"),
                "detected_at": _dwb_timestamp(row, "detected_at"),
            })
        cleaned.append(item)
    return cleaned


def validate_dwb_scan_history(payload):
    if not isinstance(payload, dict):
        raise ValueError("dwb_scan_history payload must be an object")
    kind = payload.get("kind")
    if kind not in ("scan", "report", "detection_state"):
        raise ValueError("dwb_scan_history kind not allowed")
    scan_ref = payload.get("scan_ref")
    if not isinstance(scan_ref, str) \
            or not re.fullmatch(r"[a-f0-9]{16,64}", scan_ref):
        raise ValueError("dwb_scan_history scan_ref must be hex")
    cleaned = {"kind": kind, "scan_ref": scan_ref}
    if kind == "report":
        if payload.get("report_kind") not in ("html", "pdf", "json") \
                or payload.get("gate_result", "approved") not in (
                    "approved", "denied"):
            raise ValueError("dwb_scan_history report_kind/gate_result not allowed")
        cleaned.update({
            "report_kind": payload["report_kind"],
            "gate_result": payload.get("gate_result", "approved"),
            "rows_count": _dwb_count(payload, "rows_count", 10000000),
        })
        return cleaned
    if kind == "detection_state":
        cleaned["detections"] = _dwb_detection_rows(payload, full=False)
        return cleaned
    for name in ("complete", "verified"):
        if not isinstance(payload.get(name, False), bool):
            raise ValueError(f"dwb_scan_history {name} must be a boolean")
    host_tag = payload.get("host_tag")
    if host_tag is not None and (not isinstance(host_tag, str)
                                 or not re.fullmatch(r"[A-Za-z0-9_-]{1,30}",
                                                     host_tag)):
        raise ValueError("dwb_scan_history host_tag not allowed")
    cleaned.update({
        "folder_hash": _dwb_hash(payload, "folder_hash", required=True),
        "scanned_at": _dwb_timestamp(payload, "scanned_at"),
        "duration_ms": _dwb_count(payload, "duration_ms", 3600000),
        "files_collected": _dwb_count(payload, "files_collected", 10000000),
        "total_lines": _dwb_count(payload, "total_lines"),
        "types_count": _dwb_count(payload, "types_count", 10000),
        "critical_types": _dwb_count(payload, "critical_types", 10000),
        "host_score": _dwb_count(payload, "host_score", 1000000),
        "host_tag": host_tag,
        "complete": payload.get("complete", False),
        "verified": payload.get("verified", False),
        "skipped_total": _dwb_count(payload, "skipped_total", 10000000),
        "duplicates_count": _dwb_count(payload, "duplicates_count", 10000000),
        "invalid_count": _dwb_count(payload, "invalid_count", 10000000),
        "evidence_sha256": _dwb_hash(payload, "evidence_sha256"),
        "detections": _dwb_detection_rows(payload, full=True),
    })
    return cleaned


def _database_dwb_scan_history_sql(payload):
    ref = _database_literal(payload["scan_ref"], 64)
    if payload["kind"] == "report":
        return (
            "INSERT INTO dwb_report "
            "(dwb_scan_id, scan_ref, report_kind, gate_result, rows_count) "
            "VALUES ((SELECT dwb_scan_id FROM dwb_scan "
            f"WHERE scan_ref = {ref}), {ref}, "
            f"{_database_literal(payload['report_kind'], 20)}, "
            f"{_database_literal(payload['gate_result'], 20)}, "
            f"{payload['rows_count']});\n"
            "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")
    if payload["kind"] == "detection_state":
        updates = "".join(
            "  UPDATE dwb_detection SET "
            f"state = {_database_literal(row['state'], 40)}, "
            f"status = {_database_literal(row['status'], 30)}, "
            "acknowledged_at = COALESCE("
            + (_database_timestamp(row["acknowledged_at"])
               if row.get("acknowledged_at") else "NULL")
            + ", acknowledged_at), updated_at = SYSTIMESTAMP "
            "WHERE dwb_scan_id = (SELECT dwb_scan_id FROM dwb_scan "
            f"WHERE scan_ref = {ref}) AND category = "
            f"{_database_literal(row['category'], 60)};\n"
            for row in payload["detections"])
        return ("BEGIN\n" + updates + "  COMMIT;\nEND;\n/\n"
                "SELECT 'DATABASE_OK' FROM dual;")
    detections = "".join(
        "    INSERT INTO dwb_detection "
        "(dwb_scan_id, category, severity, sla, action, state, status, "
        "files_count, lines_count, detected_at) VALUES (v_scan, "
        f"{_database_literal(row['category'], 60)}, "
        f"{_database_literal(row['severity'], 20)}, "
        f"{_database_literal(row['sla'], 30)}, "
        f"{_database_literal(row['action'], 60)}, "
        f"{_database_literal(row['state'], 40)}, "
        f"{_database_literal(row['status'], 30)}, "
        f"{row['files_count']}, {row['lines_count']}, "
        f"{_database_timestamp(row.get('detected_at'))});\n"
        for row in payload["detections"])
    return (
        "DECLARE\n  v_scan NUMBER;\n  v_exists NUMBER;\nBEGIN\n"
        f"  SELECT COUNT(*) INTO v_exists FROM dwb_scan WHERE scan_ref = {ref};\n"
        "  IF v_exists = 0 THEN\n"
        "    INSERT INTO dwb_scan "
        "(scan_ref, folder_hash, scanned_at, duration_ms, files_collected, "
        "total_lines, types_count, critical_types, host_score, host_tag, "
        "complete, verified, skipped_total, duplicates_count, invalid_count, "
        "evidence_sha256) VALUES ("
        f"{ref}, {_database_literal(payload['folder_hash'], 64)}, "
        f"{_database_timestamp(payload.get('scanned_at'))}, "
        f"{payload['duration_ms']}, {payload['files_collected']}, "
        f"{payload['total_lines']}, {payload['types_count']}, "
        f"{payload['critical_types']}, {payload['host_score']}, "
        f"{_database_literal(payload.get('host_tag'), 30)}, "
        f"{1 if payload['complete'] else 0}, "
        f"{1 if payload['verified'] else 0}, "
        f"{payload['skipped_total']}, {payload['duplicates_count']}, "
        f"{payload['invalid_count']}, "
        f"{_database_literal(payload.get('evidence_sha256'), 64)})"
        " RETURNING dwb_scan_id INTO v_scan;\n"
        + detections
        + "  END IF;\n  COMMIT;\nEND;\n/\n"
        "SELECT 'DATABASE_OK' FROM dual;")


SECURITY_KPI_EVENTS = {
    "grant_issued", "grant_expired", "screen_locked", "screen_unlocked",
    "session_paused", "session_resumed", "copy_denied",
    "export_gate_denied", "export_gate_approved", "admin_block",
}


def validate_security_kpi_event(payload):
    if not isinstance(payload, dict):
        raise ValueError("security_kpi_event payload must be an object")
    kind = payload.get("kind", "record")
    if kind not in ("record", "counts"):
        raise ValueError("security_kpi_event kind not allowed")
    if kind == "counts":
        return {"kind": "counts"}
    event_type = payload.get("event_type")
    if event_type not in SECURITY_KPI_EVENTS:
        raise ValueError("security_kpi_event event_type not allowed")
    member_ref_hash = payload.get("member_ref_hash")
    if member_ref_hash is not None and (
            not isinstance(member_ref_hash, str)
            or not re.fullmatch(r"[a-f0-9]{64}", member_ref_hash)):
        raise ValueError(
            "security_kpi_event member_ref_hash must be a sha256 hex hash")
    surface = payload.get("surface")
    if surface is not None and (
            not isinstance(surface, str)
            or not re.fullmatch(r"[a-z0-9_]{1,60}", surface)):
        raise ValueError("security_kpi_event surface not allowed")
    occurred_at = payload.get("occurred_at")
    if occurred_at is not None and (
            not isinstance(occurred_at, str)
            or not re.match(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}",
                            occurred_at)):
        raise ValueError(
            "security_kpi_event occurred_at must be an ISO timestamp")
    return {"kind": "record", "event_type": event_type,
            "member_ref_hash": member_ref_hash, "surface": surface,
            "occurred_at": occurred_at[:32] if occurred_at else None}


def _database_security_kpi_sql(payload):
    return (
        "INSERT INTO security_kpi_event "
        "(event_type, member_ref_hash, surface, occurred_at) VALUES ("
        f"{_database_literal(payload['event_type'], 60)}, "
        f"{_database_literal(payload.get('member_ref_hash'), 64)}, "
        f"{_database_literal(payload.get('surface'), 100)}, "
        f"{_database_timestamp(payload.get('occurred_at'))});\n"
        "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")


def _database_security_kpi_counts():
    result = _database_run("""
SELECT COALESCE(JSON_OBJECTAGG(event_type VALUE cnt RETURNING CLOB),
  TO_CLOB('{}'))
FROM (SELECT event_type, COUNT(*) AS cnt
      FROM security_kpi_event GROUP BY event_type);
""")
    if not result.get("ok"):
        return result
    try:
        counts = json.loads(result.get("output") or "{}")
    except ValueError as exc:
        return {"ok": False, "error": f"database kpi parse: {exc}",
                "elapsed_ms": result.get("elapsed_ms")}
    cleaned = {name: int(counts.get(name) or 0)
               for name in sorted(SECURITY_KPI_EVENTS)}
    return {"ok": True, "counts": cleaned,
            "elapsed_ms": result.get("elapsed_ms")}


def validate_log_event(payload):
    if not isinstance(payload, dict):
        raise ValueError("log_event payload must be an object")
    surface = payload.get("surface")
    if not isinstance(surface, str) or not re.fullmatch(
            r"[a-z0-9_]{1,60}", surface):
        raise ValueError("log_event surface not allowed")
    event_type = payload.get("event_type")
    if not isinstance(event_type, str) or not re.fullmatch(
            r"[a-z0-9_]{1,60}", event_type):
        raise ValueError("log_event event_type not allowed")
    cleaned = {"surface": surface, "event_type": event_type}
    for key in ("created", "changed", "removed"):
        value = payload.get(key) or []
        if not isinstance(value, list) or len(value) > 200 or not all(
                isinstance(item, str) and 1 <= len(item) <= 300
                and "\x00" not in item for item in value):
            raise ValueError(f"log_event {key} must be a path list")
        cleaned[key] = value
    watched = payload.get("watched")
    if watched is not None and (not isinstance(watched, int)
                                or isinstance(watched, bool)
                                or not 0 <= watched <= 100000):
        raise ValueError("log_event watched must be a count")
    cleaned["watched"] = watched
    return cleaned


def _database_log_event_sql(payload):
    context = json.dumps(
        {key: payload.get(key)
         for key in ("created", "changed", "removed", "watched")},
        separators=(",", ":"))
    message = (
        f"created={len(payload.get('created') or [])} "
        f"changed={len(payload.get('changed') or [])} "
        f"removed={len(payload.get('removed') or [])}")
    return (
        "INSERT INTO institute_log_event "
        "(surface, \"level\", event_type, message_sanitized, "
        "context_json) VALUES ("
        + _database_literal(payload["surface"], 60) + ", 'info', "
        + _database_literal(payload["event_type"], 60) + ", "
        + _database_literal(message, 80)
        + ", JSON(" + _database_literal(context, 1000) + "));\n"
        "COMMIT;\nSELECT 'DATABASE_OK' FROM dual;")


def _database_call(action, payload):
    if action == "profile_answers":
        return _database_profile_answers()
    if action == "record_application":
        result = _database_run(_database_application_sql(payload))
    elif action == "record_tracker":
        result = _database_run(_database_tracker_sql(payload))
    elif action == "record_dwb_scan_history":
        result = _database_run(_database_dwb_scan_history_sql(payload))
    elif action == "record_log_event":
        result = _database_run(_database_log_event_sql(payload))
    elif action == "record_security_kpi_event":
        result = _database_run(_database_security_kpi_sql(payload))
    elif action == "security_kpi_counts":
        return _database_security_kpi_counts()
    elif action == "record_navigation":
        sql = _database_navigation_sql(payload)
        if not sql:
            return {"ok": False, "error": "invalid navigation url"}
        result = _database_run(sql)
    else:
        return {"ok": False, "error": "unknown database action"}
    if result.get("ok") and "DATABASE_OK" not in result.get(
            "output", ""):
        return {"ok": False, "error": "database confirmation missing",
                "elapsed_ms": result.get("elapsed_ms")}
    return result
