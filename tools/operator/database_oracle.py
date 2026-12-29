from __future__ import annotations

import json
import os
import pathlib
import re
import time

import os
import sys

_OPERATOR_DIR = os.path.dirname(os.path.abspath(__file__))
if _OPERATOR_DIR not in sys.path:
    sys.path.insert(0, _OPERATOR_DIR)

from operator_common import _cap_str


def _database_normalized(value):
    return re.sub(r"\s+", " ", str(value or "").strip().lower())


def _database_literal(value, limit=1000):
    if value is None:
        return "NULL"
    text = str(value).replace("\x00", "")[:limit]
    return "'" + text.replace("'", "''") + "'"


def _database_timestamp(value):
    text = str(value or "")
    if re.match(r"^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}", text):
        return ("TO_TIMESTAMP_TZ("
                + _database_literal(text[:19], 32)
                + ", 'YYYY-MM-DD\"T\"HH24:MI:SS')")
    return "SYSTIMESTAMP"


def _database_run(sql, timeout=10.0):
    import shutil
    import subprocess
    if os.environ.get("DATABASE_DISABLED") == "1":
        return {"ok": False, "error": "database disabled"}
    client = os.environ.get("DATABASE_CLIENT") or shutil.which(
        "sqlplus")
    if not client:
        return {"ok": False, "error": "database client not found"}
    service = os.environ.get("DATABASE_SERVICE", "")
    if not re.fullmatch(r"[A-Za-z0-9_.-]{1,64}", service):
        return {"ok": False, "error": "invalid database service"}
    script = (
        "WHENEVER SQLERROR EXIT SQL.SQLCODE\n"
        "SET DEFINE OFF\n"
        "SET ECHO OFF FEEDBACK OFF HEADING OFF PAGESIZE 0 "
        "LINESIZE 32767 LONG 1000000 LONGCHUNKSIZE 32767 TRIMSPOOL ON\n"
        + sql.strip() + "\nEXIT\n")
    started = time.monotonic()
    try:
        result = subprocess.run(
            [client, "-s", "-L", f"/@{service}"],
            input=script, capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=timeout)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 500),
                "elapsed_ms": int((time.monotonic() - started) * 1000)}
    output = (result.stdout or "").strip()
    elapsed = int((time.monotonic() - started) * 1000)
    if result.returncode != 0:
        return {"ok": False,
                "error": _cap_str(output or result.stderr or
                                  "database call failed", 500),
                "elapsed_ms": elapsed}
    return {"ok": True, "output": output, "elapsed_ms": elapsed}


def validate_database_boot(payload):
    if not isinstance(payload, dict):
        raise ValueError("database boot payload must be an object")
    timeout_s = payload.get("timeout_s", 240)
    if (not isinstance(timeout_s, int) or isinstance(timeout_s, bool)
            or not 10 <= timeout_s <= 240):
        raise ValueError("database boot timeout_s must be an integer 10-240")
    return {"timeout_s": timeout_s}


def _database_configured():
    if os.environ.get("DATABASE_DISABLED") == "1":
        return False
    return bool(re.fullmatch(r"[A-Za-z0-9_.-]{1,64}",
                             os.environ.get("DATABASE_SERVICE", "")))


def _database_ready(timeout=6.0):
    result = _database_run(
        "SELECT 'DATABASE_READY' FROM dual;", timeout=timeout)
    return bool(result.get("ok")
                and "DATABASE_READY" in result.get("output", ""))


def _database_service_name(env_name):
    value = os.environ.get(env_name, "")
    if re.fullmatch(r"[A-Za-z0-9_.-]{1,80}", value):
        return value
    return None


def _database_service_state(name):
    if not name or os.name != "nt":
        return None
    import subprocess
    try:
        result = subprocess.run(
            ["sc.exe", "query", name], capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=15)
    except (OSError, subprocess.TimeoutExpired):
        return None
    match = re.search(r"STATE\s+:\s+\d+\s+(\w+)", result.stdout or "")
    return match.group(1).lower() if match else None


def _database_service_start(name):
    import subprocess
    try:
        result = subprocess.run(
            ["sc.exe", "start", name], capture_output=True, text=True,
            encoding="utf-8", errors="replace", timeout=60)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 300)}
    output = ((result.stdout or "") + (result.stderr or "")).strip()
    if result.returncode == 0 or "1056" in output:
        return {"ok": True}
    return {"ok": False, "error": _cap_str(output or "service start failed",
                                            300)}


def _database_sysdba_startup():
    import shutil
    import subprocess
    client = os.environ.get("DATABASE_CLIENT") or shutil.which(
        "sqlplus")
    if not client:
        return {"ok": False, "error": "database client not found"}
    script = ("WHENEVER SQLERROR CONTINUE\n"
              "STARTUP\n"
              "ALTER PLUGGABLE DATABASE ALL OPEN;\n"
              "EXIT\n")
    try:
        result = subprocess.run(
            [client, "-s", "-L", "/ as sysdba"], input=script,
            capture_output=True, text=True, encoding="utf-8",
            errors="replace", timeout=150)
    except (OSError, subprocess.TimeoutExpired) as exc:
        return {"ok": False, "error": _cap_str(exc, 300)}
    output = ((result.stdout or "") + (result.stderr or "")).strip()
    if "ORA-" in output and "ORA-01081" not in output \
            and "ORA-01109" not in output:
        return {"ok": False, "error": _cap_str(output, 300)}
    return {"ok": True}


def _database_services():
    return {
        "listener": _database_service_name(
            "DATABASE_LISTENER_SERVICE"),
        "instance": _database_service_name(
            "DATABASE_INSTANCE_SERVICE"),
    }


def database_status():
    started = time.monotonic()
    if os.environ.get("DATABASE_DISABLED") == "1":
        return {"ok": True, "state": "disabled", "elapsed_ms": 0}
    if not _database_configured():
        return {"ok": True, "state": "unconfigured", "elapsed_ms": 0}
    ready = _database_ready()
    services = {kind: _database_service_state(name)
                for kind, name in _database_services().items()}
    schema = {"tables_expected": 0, "tables_present": 0, "missing": []}
    if ready:
        _script, tables = _database_schema_statements()
        present = _database_tables_present(tables) or []
        schema = {"tables_expected": len(tables),
                  "tables_present": len(present),
                  "missing": [name for name in tables
                              if name not in present]}
    return {"ok": True, "state": "ready" if ready else "absent",
            "services": services, "schema": schema,
            "elapsed_ms": int((time.monotonic() - started) * 1000)}


def database_start(timeout_s=240):
    started = time.monotonic()

    def elapsed():
        return int((time.monotonic() - started) * 1000)

    if os.environ.get("DATABASE_DISABLED") == "1":
        return {"ok": False, "state": "disabled",
                "error": "database disabled", "elapsed_ms": elapsed()}
    if not _database_configured():
        return {"ok": False, "state": "unconfigured",
                "error": "database service not configured",
                "elapsed_ms": elapsed()}
    if _database_ready():
        schema = _database_ensure_schema()
        if not schema.get("ok"):
            return {"ok": False, "state": "schema_failed",
                    "already_running": True, "started": [],
                    "schema": schema,
                    "error": schema.get("error", "schema incomplete"),
                    "elapsed_ms": elapsed()}
        return {"ok": True, "state": "ready", "already_running": True,
                "started": [], "schema": schema,
                "elapsed_ms": elapsed()}
    started_services = []
    errors = []
    for kind in ("listener", "instance"):
        name = _database_services()[kind]
        if not name:
            continue
        if _database_service_state(name) == "running":
            continue
        result = _database_service_start(name)
        if result.get("ok"):
            started_services.append(kind)
        else:
            errors.append(kind + ": " + str(result.get("error", "")))
    deadline = started + timeout_s
    sysdba_tried = False
    while time.monotonic() < deadline:
        if _database_ready():
            schema = _database_ensure_schema()
            if not schema.get("ok"):
                return {"ok": False, "state": "schema_failed",
                        "already_running": False,
                        "started": started_services, "schema": schema,
                        "error": schema.get("error",
                                            "schema incomplete"),
                        "elapsed_ms": elapsed()}
            return {"ok": True, "state": "ready",
                    "already_running": False,
                    "started": started_services, "schema": schema,
                    "elapsed_ms": elapsed()}
        if (not sysdba_tried
                and time.monotonic() - started > 90):
            sysdba_tried = True
            result = _database_sysdba_startup()
            if result.get("ok"):
                started_services.append("instance_open")
            else:
                errors.append("instance_open: "
                              + str(result.get("error", "")))
        time.sleep(2)
    return {"ok": False, "state": "failed", "started": started_services,
            "error": _cap_str("; ".join(errors)
                              or "database not ready before timeout", 500),
            "elapsed_ms": elapsed()}


DATABASE_SCHEMA_FILES = ("career_schema.sql", "security_schema.sql",
                         "dwb_schema.sql", "courses_schema.sql")


def _database_schema_dir():
    configured = os.environ.get("DATABASE_SCHEMA_DIR", "")
    candidates = [configured] if configured else []
    here = pathlib.Path(__file__).resolve()
    candidates.append(str(here.parent.parent.parent / "priv" / "repo"
                          / "migrations"))
    for candidate in candidates:
        if candidate and os.path.isdir(candidate):
            return candidate
    return None


def _database_schema_statements():
    directory = _database_schema_dir()
    if not directory:
        return None, []
    statements = []
    tables = []
    for name in DATABASE_SCHEMA_FILES:
        path = os.path.join(directory, name)
        if not os.path.isfile(path):
            return None, []
        text = pathlib.Path(path).read_text(encoding="utf-8")
        tables.extend(re.findall(
            r"(?im)^CREATE TABLE\s+(\w+)\s*\(", text))
        text = re.sub(r"(?im)^CREATE TABLE\s+",
                      "CREATE TABLE IF NOT EXISTS ", text)
        text = re.sub(r"(?im)^CREATE UNIQUE INDEX\s+",
                      "CREATE UNIQUE INDEX IF NOT EXISTS ", text)
        text = re.sub(r"(?im)^CREATE INDEX\s+",
                      "CREATE INDEX IF NOT EXISTS ", text)
        statements.append(text.strip())
    return "\n".join(statements), sorted(set(tables))


def _database_tables_present(tables):
    if not tables:
        return []
    names = ",".join(_database_literal(name.upper(), 64)
                     for name in tables)
    result = _database_run(
        "SELECT table_name FROM user_tables "
        f"WHERE table_name IN ({names});", timeout=15)
    if not result.get("ok"):
        return None
    found = {line.strip().lower()
             for line in result.get("output", "").splitlines()
             if line.strip()}
    return [name for name in tables if name.lower() in found]


def _database_ensure_schema():
    started = time.monotonic()
    script, tables = _database_schema_statements()
    if script is None:
        return {"ok": False, "error": "database schema files not found",
                "tables_expected": 0, "tables_present": 0, "missing": []}
    present_before = _database_tables_present(tables)
    indexes = sorted(set(re.findall(
        r"(?im)^CREATE (?:UNIQUE )?INDEX(?: IF NOT EXISTS)?\s+(\w+)",
        script)))
    if present_before is not None and len(present_before) == len(tables):
        names = ",".join(_database_literal(name.upper(), 64)
                         for name in indexes)
        probe = _database_run(
            "SELECT COUNT(*) FROM user_indexes "
            f"WHERE index_name IN ({names});", timeout=15)
        found = re.search(r"(\d+)", probe.get("output", "")) \
            if probe.get("ok") else None
        if found and int(found.group(1)) >= len(indexes):
            return {"ok": True, "tables_expected": len(tables),
                    "tables_present": len(tables), "missing": [],
                    "created": [], "indexes_expected": len(indexes),
                    "elapsed_ms": int((time.monotonic() - started)
                                      * 1000)}
    result = _database_run(script, timeout=90)
    if not result.get("ok"):
        return {"ok": False,
                "error": _cap_str(result.get("error", "schema failed"),
                                  500),
                "tables_expected": len(tables),
                "tables_present": len(present_before or []),
                "missing": [name for name in tables
                            if name not in (present_before or [])]}
    present = _database_tables_present(tables)
    missing = [name for name in tables if name not in (present or [])]
    created = [name for name in (present or [])
               if name not in (present_before or [])]
    return {"ok": not missing, "tables_expected": len(tables),
            "tables_present": len(present or []), "missing": missing,
            "created": created,
            "elapsed_ms": int((time.monotonic() - started) * 1000)}


class _DatabaseTunnel:
    def __init__(self, maxsize=200):
        import queue
        import threading
        self.queue = queue.Queue(maxsize=maxsize)
        self.dropped = 0
        self.written = 0
        self.thread = threading.Thread(target=self._writer, daemon=True)
        self.thread.start()

    def record(self, command, ok, elapsed_ms):
        event = {"command": command, "ok": bool(ok),
                 "elapsed_ms": int(elapsed_ms)}
        try:
            self.queue.put_nowait(event)
        except Exception:
            self.dropped += 1

    def _writer(self):
        import queue as queue_module
        while True:
            try:
                first = self.queue.get(timeout=1)
            except queue_module.Empty:
                continue
            batch = [first]
            while len(batch) < 20:
                try:
                    batch.append(self.queue.get_nowait())
                except queue_module.Empty:
                    break
            try:
                self._write(batch)
            finally:
                for _ in batch:
                    self.queue.task_done()

    def _write(self, batch):
        rows = []
        for event in batch:
            level = "info" if event["ok"] else "error"
            context = json.dumps(event, separators=(",", ":"))
            rows.append(
                "INSERT INTO institute_log_event "
                "(surface, \"level\", event_type, message_sanitized, "
                "context_json) VALUES ('operator', "
                + _database_literal(level, 30)
                + ", 'catalog_action', "
                + _database_literal(event["command"], 80)
                + ", JSON(" + _database_literal(context, 1000) + "));")
        result = _database_run("\n".join(rows) + "\nCOMMIT;",
                               timeout=10)
        if result.get("ok"):
            self.written += len(batch)
        else:
            self.dropped += len(batch)

    def flush(self, timeout=2.0):
        deadline = time.monotonic() + timeout
        while time.monotonic() < deadline:
            if self.queue.empty():
                return True
            time.sleep(0.05)
        return self.queue.empty()


_DATABASE_TUNNEL = None


def _database_tunnel():
    global _DATABASE_TUNNEL
    if _DATABASE_TUNNEL is None and _database_configured():
        _DATABASE_TUNNEL = _DatabaseTunnel()
    return _DATABASE_TUNNEL


def _database_profile_answers():
    result = _database_run("""
SELECT COALESCE(JSON_ARRAYAGG(
  JSON_OBJECT(
    'profile_answer_id' VALUE p.profile_answer_id,
    'question_text' VALUE q.question_text,
    'question_normalized' VALUE q.question_normalized,
    'question_type' VALUE p.question_type,
    'skill' VALUE p.skill,
    'answer_text' VALUE p.answer_text,
    'basis' VALUE p.basis
    RETURNING CLOB)
  RETURNING CLOB), TO_CLOB('[]'))
FROM profile_answer p
LEFT JOIN application_question q
  ON q.application_question_id = p.application_question_id
WHERE p.valid_to IS NULL
  AND p.valid_from <= SYSTIMESTAMP;
""")
    if not result.get("ok"):
        return result
    try:
        answers = json.loads(result.get("output") or "[]")
    except ValueError as exc:
        return {"ok": False, "error": f"database answer parse: {exc}",
                "elapsed_ms": result.get("elapsed_ms")}
    return {"ok": True, "answers": answers if isinstance(answers, list)
            else [], "elapsed_ms": result.get("elapsed_ms")}

def validate_knowledge_station(payload):
    if not isinstance(payload, dict):
        raise ValueError("knowledge station payload must be an object")
    station = payload.get("station")
    if not isinstance(station, int) or isinstance(station, bool) or not 1 <= station <= 43:
        raise ValueError("station must be an integer 1-43")
    phase = payload.get("phase", "collection")
    phases = ("planning_and_direction", "collection", "processing",
              "analysis_and_production", "dissemination")
    if phase not in phases:
        raise ValueError("phase not declared")
    return {"station": station, "phase": phase}


def knowledge_station(station, phase="collection"):
    if not _database_configured():
        return {"ok": False, "error": "database not configured"}
    offset = station - 1
    sql = f"""
SELECT course_code || '|' || family_code || '|' || page_count || '|' ||
       checkpoint_count || '|' || pages_read || '|' || reading_state
FROM course_catalog ORDER BY course_code
OFFSET {offset} ROWS FETCH NEXT 1 ROWS ONLY;
SELECT LISTAGG(term_text, ', ') WITHIN GROUP (ORDER BY opportunity_score DESC)
FROM (SELECT t.term_text, t.opportunity_score
      FROM knowledge_term t
      JOIN knowledge_term_course tc ON tc.term_id = t.term_id
      JOIN (SELECT course_code FROM course_catalog ORDER BY course_code
            OFFSET {offset} ROWS FETCH NEXT 1 ROWS ONLY) c
        ON c.course_code = tc.course_code
      WHERE t.intent_phase = '{phase}'
      ORDER BY t.opportunity_score DESC FETCH FIRST 5 ROWS ONLY);
SELECT COUNT(*) || '|' || SUM(page_count) FROM course_catalog;
"""
    result = _database_run(sql, timeout=15)
    if not result.get("ok"):
        return result
    lines = [line.strip() for line in result["output"].splitlines() if line.strip()]
    if len(lines) < 3:
        return {"ok": False, "error": "station not found in database", "lines": lines}
    code, family, pages, checkpoints, pages_read, reading = lines[0].split("|")
    total_courses, total_pages = lines[2].split("|")
    return {"ok": True, "station": station, "phase": phase,
            "course_code": code, "family_code": family,
            "page_count": int(pages), "checkpoint_count": int(checkpoints),
            "pages_read": int(pages_read), "reading_state": reading,
            "terms": lines[1], "total_courses": int(total_courses),
            "total_pages": int(total_pages),
            "elapsed_ms": result.get("elapsed_ms")}
