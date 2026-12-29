import base64
import json
import unittest
from unittest import mock
from test_harness import cdp, database_records, server
from job_search_support import FakeJobSurface, JobSearchBase


class JobSearchRecordsTests(JobSearchBase, unittest.TestCase):
    def test_navigation_sanitize_sla_and_predict(self):
        clean = cdp.sanitize_navigation_url(
            "https://user:pass@example.com/jobs/abcdefghijklmnopqrstuvwxyz0123456789"
            "?token=abc&keywords=elixir#fragment")
        self.assertNotIn("user", clean)
        self.assertNotIn("abc", clean)
        self.assertNotIn("fragment", clean)
        self.assertIn("keywords=elixir", clean)
        self.assertIn("/jobs/[id]", clean)
        events = [
            {"url": "https://example.com/jobs", "duration_ms": 100,
             "sla_ms": 1000},
            {"url": "https://example.com/jobs/apply",
             "duration_ms": 2000, "sla_ms": 1000},
            {"url": "https://example.com/jobs", "duration_ms": 100,
             "sla_ms": 1000},
            {"url": "https://example.com/jobs/apply",
             "duration_ms": 3000, "sla_ms": 1000},
            {"url": "https://example.com/jobs", "duration_ms": 100,
             "sla_ms": 1000},
            {"url": "https://example.com/profile",
             "duration_ms": 500, "sla_ms": 1000},
        ]
        prediction = cdp.predict_navigation(
            events, "https://example.com/jobs")
        self.assertEqual(prediction["sample_size"], 3)
        self.assertEqual(prediction["next"][0]["url"],
                         "https://example.com/jobs/apply")
        self.assertEqual(prediction["next"][0]["count"], 2)
        self.assertGreater(prediction["sla_breach_rate"], 0.5)
        sql = cdp._database_navigation_sql({
            "surface": "career",
            "url": "https://example.com/jobs?session=secret",
            "duration_ms": 20000})
        self.assertNotIn("secret", sql)
        self.assertIn("navigation_event", sql)
        self.assertIn(", 0,", sql)
        self.assertIn("dwb_alert", sql)
        identified = cdp.classify_navigation_url(
            "http://203.0.113.10/login/verify-account?token=abc",
            "browser")
        self.assertEqual(identified["category"], "auth_checkpoint")
        self.assertGreaterEqual(identified["risk_score"], 70)
        self.assertNotIn("abc", identified["url_sanitized"])

    def test_parse_modal_stage_and_tracker_counts(self):
        self.assertEqual(
            cdp.parse_modal_stage(["Resume*", "2/4 pages", "Next"]),
            {"stage": 2, "stage_total": 4, "label": "2/4"})
        self.assertEqual(
            cdp.parse_modal_stage(["Step 3 of 4"])["label"], "3/4")
        self.assertIsNone(cdp.parse_modal_stage(["22 results"]))
        self.assertEqual(
            cdp.parse_tracker_counts(
                ["Saved · 1", "Applied · 2", "Interview · 0"]),
            {"saved": 1, "applied": 2, "interview": 0})

    def test_dwb_scan_history_validation_and_sql(self):
        import hashlib
        digest = hashlib.sha256(b"folder").hexdigest()
        payload = {
            "kind": "scan", "scan_ref": "a" * 32, "folder_hash": digest,
            "folder": "D:/private/folder", "duration_ms": 120,
            "files_collected": 3, "total_lines": 42, "types_count": 1,
            "critical_types": 1, "host_score": 10, "host_tag": "red",
            "complete": True, "verified": True,
            "detections": [{
                "category": "cookies", "severity": "critical",
                "sla": "15 min", "action": "revoke session",
                "state": "observed", "status": "PENDING_REVOCATION",
                "files_count": 2, "lines_count": 30,
                "path": "D:/private/cookies.log"}]}
        cleaned = cdp.validate_dwb_scan_history(payload)
        self.assertNotIn("private", str(cleaned))
        sql = cdp._database_dwb_scan_history_sql(cleaned)
        self.assertIn("INSERT INTO dwb_scan", sql)
        self.assertIn("INSERT INTO dwb_detection", sql)
        self.assertNotIn("private", sql)
        for bad in (dict(payload, folder_hash="D:/private"),
                    dict(payload, scan_ref="not-hex"),
                    dict(payload, detections=[dict(
                        payload["detections"][0], category="evil")])):
            with self.assertRaises(ValueError):
                cdp.validate_dwb_scan_history(bad)
        report = cdp._database_dwb_scan_history_sql(
            cdp.validate_dwb_scan_history({
                "kind": "report", "scan_ref": "a" * 32,
                "report_kind": "html", "rows_count": 1}))
        self.assertIn("INSERT INTO dwb_report", report)
        state = cdp._database_dwb_scan_history_sql(
            cdp.validate_dwb_scan_history({
                "kind": "detection_state", "scan_ref": "a" * 32,
                "detections": [{"category": "cookies", "state": "validated",
                                "status": "PENDING_REVOCATION"}]}))
        self.assertIn("UPDATE dwb_detection", state)

    def test_security_kpi_event_validation_and_sql(self):
        digest = "a" * 64
        cleaned = cdp.validate_security_kpi_event({
            "event_type": "screen_locked", "member_ref_hash": digest,
            "surface": "dwb_monitoring",
            "occurred_at": "2026-12-28T06:20:00Z",
            "member": "raw-account"})
        self.assertNotIn("raw-account", str(cleaned))
        sql = cdp._database_security_kpi_sql(cleaned)
        self.assertIn("INSERT INTO security_kpi_event", sql)
        self.assertIn("'screen_locked'", sql)
        self.assertNotIn("raw-account", sql)
        anonymous = cdp.validate_security_kpi_event(
            {"event_type": "copy_denied"})
        self.assertIsNone(anonymous["member_ref_hash"])
        self.assertIn("NULL", cdp._database_security_kpi_sql(anonymous))
        self.assertEqual(
            cdp.validate_security_kpi_event({"kind": "counts"}),
            {"kind": "counts"})
        for bad in ({"event_type": "lock"},
                    {"event_type": "copy_denied",
                     "member_ref_hash": "raw-account"},
                    {"event_type": "copy_denied",
                     "surface": "Bad Surface"},
                    {"kind": "wipe"},
                    {"event_type": "copy_denied",
                     "occurred_at": "yesterday"}):
            with self.assertRaises(ValueError):
                cdp.validate_security_kpi_event(bad)
        payload = base64.b64encode(json.dumps(
            {"kind": "counts"}).encode()).decode()
        parsed = cdp._validate_args("security_kpi_event", [payload])
        self.assertEqual(parsed["security_kpi_event"], {"kind": "counts"})
        with mock.patch.object(database_records, "_database_run", return_value={
                "ok": True, "elapsed_ms": 7,
                "output": json.dumps({"copy_denied": 2})}):
            result = cdp._database_call("security_kpi_counts",
                                        {"kind": "counts"})
        self.assertTrue(result["ok"])
        self.assertEqual(result["counts"]["copy_denied"], 2)
        self.assertEqual(result["counts"]["screen_locked"], 0)
        self.assertEqual(len(result["counts"]), 10)

    def test_log_event_validation_and_sql(self):
        cleaned = cdp.validate_log_event({
            "surface": "filesystem_watch",
            "event_type": "skeleton_change",
            "created": [], "changed": ["MEMORY.md"], "removed": [],
            "watched": 164, "raw": "must-not-pass"})
        self.assertNotIn("must-not-pass", str(cleaned))
        sql = cdp._database_log_event_sql(cleaned)
        self.assertIn("INSERT INTO institute_log_event", sql)
        self.assertIn("'filesystem_watch'", sql)
        self.assertIn("MEMORY.md", sql)
        for bad in ({"surface": "Bad Surface",
                     "event_type": "skeleton_change"},
                    {"surface": "filesystem_watch",
                     "event_type": "skeleton_change",
                     "changed": "MEMORY.md"},
                    {"surface": "filesystem_watch",
                     "event_type": "skeleton_change",
                     "watched": -1}):
            with self.assertRaises(ValueError):
                cdp.validate_log_event(bad)
        payload = base64.b64encode(json.dumps(cleaned).encode()).decode()
        parsed = cdp._validate_args("log_event", [payload])
        self.assertEqual(parsed["log_event"], cleaned)

    def test_application_cap_respected(self):
        jobs = [{"title": f"Elixir Engineer {position}",
                 "company": f"Company{position}", "easy": True,
                 "confirm": True}
                for position in range(1, 5)]
        surface = FakeJobSurface(jobs, page="results")
        result = self.run_search(
            surface, self.payload(max_applications=2))
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["sent_count"], 2)
        self.assertEqual(len(result["applications"]), 2)
        self.assertEqual(len(surface.submitted), 2)

    def test_collect_phase_and_checkpoint_stop(self):
        jobs = [{"title": "Elixir Engineer", "company": "Acme",
                 "easy": True}]
        surface = FakeJobSurface(jobs, page="results")
        surface.applied_filters = ["Past week", "Senior", "Easy Apply"]
        events = []
        result = self.run_search(
            surface, self.payload(phase="collect", apply=False), events)
        self.assertTrue(result["ok"], result)
        self.assertEqual([event["ring"] for event in events],
                         ["collect"])
        self.assertEqual(result["applications"], [])
        stopped = FakeJobSurface(jobs, stop="checkpoint")
        result = self.run_search(stopped, self.payload())
        self.assertFalse(result["ok"])
        self.assertEqual(result["stop"], "checkpoint")
        self.assertEqual(stopped.acts(), [])

    def test_cli_and_server_job_search(self):
        payload = base64.b64encode(json.dumps(
            self.payload()).encode()).decode()
        parsed = cdp._validate_args("job_search", [payload])
        self.assertEqual(parsed["job_search"]["query"],
                         "Elixir Phoenix developer remote")
        with self.assertRaises(ValueError):
            cdp._validate_args("job_search", [base64.b64encode(
                json.dumps({"query": "x",
                            "max_applications": 99}).encode()).decode()])
        captured = []

        def fake_call(tool, arguments):
            captured.append(arguments["command"])
            return "{}", False

        with mock.patch.object(server, "call_agent", fake_call):
            response = server.handle({
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": {"name": "cdp_job_search",
                           "arguments": self.payload()}})
            self.assertFalse(response["result"]["isError"])
            response = server.handle({
                "jsonrpc": "2.0", "id": 2, "method": "tools/call",
                "params": {"name": "cdp_job_search", "arguments": {
                    "query": "x", "max_applications": 99}}})
            self.assertEqual(response["error"]["code"], -32602)
        self.assertIn("job_search", captured[0])
        encoded = captured[0].rsplit("'", 2)[-2]
        self.assertEqual(json.loads(base64.b64decode(encoded)),
                         self.payload())
