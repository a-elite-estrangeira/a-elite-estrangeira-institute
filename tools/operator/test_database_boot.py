import os
import pathlib
import unittest
from unittest import mock
from test_harness import cdp, database_oracle


class DatabaseBootTests(unittest.TestCase):
    def test_validate_database_boot_bounds(self):
        self.assertEqual(cdp.validate_database_boot({}),
                         {"timeout_s": 240})
        self.assertEqual(cdp.validate_database_boot({"timeout_s": 60}),
                         {"timeout_s": 60})
        for bad in ({"timeout_s": 5}, {"timeout_s": 999},
                    {"timeout_s": True}, {"timeout_s": "60"}):
            with self.assertRaises(ValueError):
                cdp.validate_database_boot(bad)
        parsed = cdp._validate_args("database_start", [])
        self.assertEqual(parsed["database_boot"], {"timeout_s": 240})

    def test_database_start_already_ready_starts_nothing(self):
        with mock.patch.dict(os.environ,
                             {"DATABASE_SERVICE": "TESTPDB1"}), \
                mock.patch.object(database_oracle, "_database_ready",
                                  return_value=True), \
                mock.patch.object(database_oracle, "_database_ensure_schema",
                                  return_value={"ok": True, "tables_expected": 24, "tables_present": 24, "missing": [], "created": []}), \
                mock.patch.object(database_oracle, "_database_service_start") as start:
            result = cdp.database_start(60)
        self.assertTrue(result["ok"])
        self.assertTrue(result["already_running"])
        self.assertEqual(result["started"], [])
        start.assert_not_called()

    def test_database_start_starts_services_then_ready(self):
        ready = iter([False, True])
        with mock.patch.dict(os.environ, {
                "DATABASE_SERVICE": "TESTPDB1",
                "DATABASE_LISTENER_SERVICE": "ListenerSvc",
                "DATABASE_INSTANCE_SERVICE": "InstanceSvc"}), \
                mock.patch.object(database_oracle, "_database_ready",
                                  side_effect=lambda **kw: next(ready)), \
                mock.patch.object(database_oracle, "_database_service_state",
                                  return_value="stopped"), \
                mock.patch.object(database_oracle, "_database_ensure_schema",
                                  return_value={"ok": True, "tables_expected": 24, "tables_present": 24, "missing": [], "created": []}), \
                mock.patch.object(database_oracle, "_database_service_start",
                                  return_value={"ok": True}) as start:
            result = cdp.database_start(60)
        self.assertTrue(result["ok"])
        self.assertFalse(result["already_running"])
        self.assertEqual(result["started"], ["listener", "instance"])
        self.assertEqual(start.call_count, 2)

    def test_database_start_unconfigured_declares_failure(self):
        env = {k: v for k, v in os.environ.items()
               if not k.startswith("DATABASE")}
        with mock.patch.dict(os.environ, env, clear=True):
            result = cdp.database_start(60)
            status = cdp.database_status()
        self.assertFalse(result["ok"])
        self.assertEqual(result["state"], "unconfigured")
        self.assertEqual(status["state"], "unconfigured")

    def test_schema_statements_cover_all_stations_idempotent(self):
        script, tables = cdp._database_schema_statements()
        self.assertIsNotNone(script)
        self.assertEqual(len(tables), 32)
        for name in ("job_application", "profile_answer",
                     "navigation_event", "institute_log_event",
                     "security_kpi_event", "dwb_scan", "course_page",
                     "course_page_content", "knowledge_term",
                     "knowledge_page_vector"):
            self.assertIn(name, tables)
        self.assertNotIn("CREATE TABLE job_", script.replace(
            "CREATE TABLE IF NOT EXISTS job_", ""))
        self.assertIn("CREATE TABLE IF NOT EXISTS job_application",
                      script)
        self.assertIn("CREATE INDEX IF NOT EXISTS", script)

    def test_ensure_schema_recreates_missing_table(self):
        present = [[], None]
        calls = []

        def fake_run(sql, timeout=10.0):
            calls.append(sql)
            return {"ok": True, "output": "", "elapsed_ms": 1}

        def fake_present(tables):
            return present.pop(0) if present else tables

        with mock.patch.object(database_oracle, "_database_run", fake_run), \
                mock.patch.object(database_oracle, "_database_tables_present",
                                  side_effect=[[], None]) as probe:
            probe.side_effect = [[], [
                name for name in
                cdp._database_schema_statements()[1]]]
            result = cdp._database_ensure_schema()
        self.assertTrue(result["ok"])
        self.assertEqual(result["tables_expected"], 32)
        self.assertEqual(result["tables_present"], 32)
        self.assertEqual(len(result["created"]), 32)
        self.assertEqual(result["missing"], [])

    def test_tunnel_records_action_without_element_text(self):
        written = []
        with mock.patch.dict(os.environ,
                             {"DATABASE_SERVICE": "TESTPDB1"}), \
                mock.patch.object(
                    database_oracle, "_database_run",
                    side_effect=lambda sql, timeout=10.0: (
                        written.append(sql),
                        {"ok": True, "output": ""})[1]):
            tunnel = cdp._DatabaseTunnel()
            tunnel.record("act", True, 123)
            tunnel.record("spy", False, 45)
            self.assertTrue(tunnel.flush(timeout=5))
        self.assertEqual(tunnel.written, 2)
        self.assertEqual(tunnel.dropped, 0)
        joined = "\n".join(written)
        self.assertIn("institute_log_event", joined)
        self.assertIn("catalog_action", joined)
        self.assertIn("act", joined)

    def test_foreground_restore_never_unmaximizes(self):
        operator_dir = pathlib.Path(cdp.__file__).parent
        source = "\n".join(
            path.read_text(encoding="utf-8")
            for path in sorted(operator_dir.glob("*.py"))
            if path.name != pathlib.Path(__file__).name)
        self.assertEqual(source.count("if (IsIconic(hwnd)) ShowWindow(hwnd, 9);"), 3)
        self.assertEqual(source.count("else if (IsZoomed(hwnd)) ShowWindow(hwnd, 3);"), 3)
        self.assertNotIn("SetWindowPos(hwnd, IntPtr.Zero, -32000, -32000, 1366, 727", source)
        self.assertNotIn("SetWindowPos(hwnd, IntPtr.Zero, 0, 0, 1366, 727", source)
