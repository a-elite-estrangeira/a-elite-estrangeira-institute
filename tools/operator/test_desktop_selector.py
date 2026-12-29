import base64
import json
import unittest
from unittest import mock
from test_harness import cdp, server


def desktop_tree():
    def node(role, name, path, children=()):
        return {"role": role, "name": name, "class": "", "path": path,
                "rect": [0, 0, 10, 10], "enabled": True,
                "offscreen": False, "runtimeId": path,
                "children": list(children)}
    return node("element", "Desktop", "", [
        node("window", "Downloads", "0", [
            node("list", "files", "0/0", [
                node("listitem", "a.txt", "0/0/0"),
                node("listitem", "b.txt", "0/0/1"),
            ]),
            node("button", "Rename", "0/1"),
        ]),
        node("window", "Other", "1", [
            node("button", "Rename", "1/0"),
        ]),
    ])


class DesktopSelectorTests(unittest.TestCase):
    def runner(self, act_results=()):
        calls = []
        queue = list(act_results)

        def run(mode, arg=""):
            calls.append((mode, arg))
            if mode == "tree":
                return {"tree": desktop_tree(), "nodes": 8,
                        "dead": 0, "truncated": False}
            if mode in ("act_path", "set_path"):
                return queue.pop(0) if queue else {
                    "ok": True, "acted": True, "pattern": "invoke"}
            return {"ok": False, "error": f"unexpected mode {mode}"}

        run.calls = calls
        return run

    def test_desktop_find_selector_axes_and_shadow(self):
        run = self.runner()
        result = cdp.desktop(
            "find",
            "//listitem[name='a.txt']/following-sibling::listitem",
            runner=run)
        self.assertTrue(result["ok"])
        self.assertEqual([item["name"] for item in result["found"]],
                         ["b.txt"])
        self.assertEqual(result["found"][0]["role"], "listitem")
        self.assertEqual(result["mode"], "selector")
        self.assertGreaterEqual(result["shadow"]["hits"], 1)
        self.assertEqual(
            [phase["phase"] for phase in result["phases"]],
            list(cdp.PHASES))
        self.assertTrue(all(phase["status"] == "ok"
                            for phase in result["phases"]))

    def test_desktop_find_window_alias_and_legacy_name(self):
        run = self.runner()
        result = cdp.desktop(
            "find", "//window[Name='Downloads']//button[name='Rename']",
            runner=run)
        self.assertEqual(result["total"], 1)
        self.assertEqual(result["found"][0]["path"], "0/1")
        legacy = cdp.desktop("find", "Rename", runner=self.runner())
        self.assertEqual(legacy["total"], 2)
        self.assertTrue(legacy["ambiguous"])
        substring = cdp.desktop("find", "Ren", runner=self.runner())
        self.assertEqual(substring["total"], 2)

    def test_desktop_invalid_selector_fails_planning(self):
        run = self.runner()
        result = cdp.desktop("find", "//bogus-axis::button", runner=run)
        self.assertFalse(result["ok"])
        self.assertEqual(result["found"], [])
        self.assertEqual(run.calls, [])
        self.assertEqual(result["phases"][0]["status"], "failed")
        self.assertTrue(all(phase["status"] == "skipped"
                            for phase in result["phases"][1:]))

    def test_desktop_act_retries_after_element_death(self):
        run = self.runner(act_results=[
            {"ok": False, "acted": False, "dead": True,
             "error": "element died before act"},
            {"ok": True, "acted": True, "pattern": "invoke"},
        ])
        result = cdp.desktop(
            "act", "//window[name='Downloads']//button[name='Rename']",
            runner=run)
        self.assertTrue(result["ok"])
        self.assertEqual(result["attempts"], 2)
        self.assertTrue(result["recovered"])
        self.assertEqual(result["remaining"], 1)
        self.assertEqual(
            [mode for mode, _ in run.calls],
            ["windows", "tree", "act_path", "windows", "tree",
             "act_path", "windows", "tree"])

    def test_desktop_act_no_pattern_does_not_retry(self):
        run = self.runner(act_results=[
            {"ok": False, "acted": False, "dead": False, "stale": False}])
        result = cdp.desktop("act", "Rename", runner=run)
        self.assertFalse(result["ok"])
        self.assertEqual(result["attempts"], 1)
        self.assertTrue(result["ambiguous"])


class DesktopSetTests(unittest.TestCase):
    def test_desktop_set_value_verified_and_request(self):
        run = DesktopSelectorTests().runner(act_results=[{
            "ok": True, "set": True, "acted": True, "pattern": "value",
            "value": "C:\\resumes\\a.pdf", "name": "File name:",
            "verified": True}])
        result = cdp.desktop(
            "set", "//window[name='Downloads']//button[name='Rename']",
            runner=run, value="C:\\resumes\\a.pdf")
        self.assertTrue(result["ok"])
        self.assertEqual(result["pattern"], "value")
        self.assertTrue(result["verified"])
        self.assertEqual(result["value"], "C:\\resumes\\a.pdf")
        self.assertEqual(result["set"]["name"], "Rename")
        set_arg = json.loads(
            [arg for mode, arg in run.calls if mode == "set_path"][0])
        self.assertEqual(set_arg["value"], "C:\\resumes\\a.pdf")
        self.assertEqual(set_arg["path"], "0/1")

    def test_desktop_set_retries_after_element_death(self):
        run = DesktopSelectorTests().runner(act_results=[
            {"ok": False, "set": False, "dead": True,
             "error": "element died before act"},
            {"ok": True, "set": True, "acted": True,
             "pattern": "value", "value": "x", "verified": True},
        ])
        result = cdp.desktop("set", "Rename", runner=run, value="x")
        self.assertTrue(result["ok"])
        self.assertEqual(result["attempts"], 2)
        self.assertTrue(result["recovered"])

    def test_desktop_set_no_value_pattern_does_not_retry(self):
        run = DesktopSelectorTests().runner(act_results=[
            {"ok": False, "set": False, "acted": False,
             "dead": False, "stale": False, "verified": False}])
        result = cdp.desktop("set", "Rename", runner=run, value="x")
        self.assertFalse(result["ok"])
        self.assertEqual(result["attempts"], 1)
        self.assertIn("value pattern", result["error"])

    def test_desktop_set_unverified_readback_is_not_ok(self):
        run = DesktopSelectorTests().runner(act_results=[{
            "ok": False, "set": True, "acted": True, "pattern": "value",
            "value": "other", "verified": False}])
        result = cdp.desktop("set", "Rename", runner=run, value="x")
        self.assertFalse(result["ok"])
        self.assertFalse(result["verified"])
        self.assertEqual(result["attempts"], 1)

    def test_desktop_ps_pattern_order_and_set_contract(self):
        ps = cdp.DESKTOP_PS
        act_section = ps[ps.index("$mode -eq 'act_path'"):]
        order = [act_section.index(marker) for marker in (
            "InvokePattern", "SelectionItemPattern", "TogglePattern",
            "TryLegacyDefault $el")]
        self.assertEqual(order, sorted(order))
        for marker in ("LegacyIAccessiblePattern", "DoDefaultAction",
                       "Current.DefaultAction", "$mode -eq 'set_path'",
                       "ValuePattern", "SetValue([string]$request.value)",
                       "Current.IsReadOnly", "verified",
                       "function ClickElement", "function TypeIntoElement",
                       "mouse_event", "SendKeys"):
            self.assertIn(marker, ps)

    def test_cli_and_server_desktop_set_resume_swap(self):
        parsed = cdp._validate_args(
            "desktop_set", ["//text[name*='File name']", "C:\\a.pdf"])
        self.assertEqual(parsed["value"], "C:\\a.pdf")
        payload = base64.b64encode(json.dumps(
            {"files": ["a.pdf", "b.pdf"]}).encode()).decode()
        self.assertEqual(
            cdp._validate_args("resume_swap", [payload])["files"],
            ["a.pdf", "b.pdf"])
        with self.assertRaises(ValueError):
            cdp._validate_args("resume_swap", [
                base64.b64encode(b'{"files": []}').decode()])
        captured = []

        def fake_call(tool, arguments):
            captured.append(arguments["command"])
            return "{}", False

        with mock.patch.object(server, "call_agent", fake_call):
            response = server.handle({
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": {"name": "cdp_desktop_set", "arguments": {
                    "text": "//text[name*='File name']",
                    "value": "C:\\a.pdf"}}})
            self.assertFalse(response["result"]["isError"])
            response = server.handle({
                "jsonrpc": "2.0", "id": 2, "method": "tools/call",
                "params": {"name": "cdp_resume_swap", "arguments": {
                    "files": ["a.pdf", "b.pdf"]}}})
            self.assertFalse(response["result"]["isError"])
            response = server.handle({
                "jsonrpc": "2.0", "id": 3, "method": "tools/call",
                "params": {"name": "cdp_resume_swap", "arguments": {
                    "files": "a.pdf"}}})
            self.assertEqual(response["error"]["code"], -32602)
        self.assertIn("desktop_set", captured[0])
        self.assertIn("C:\\a.pdf", captured[0])
        self.assertTrue(
            server.build_cdp_command("desktop_set", "x", "")
            .endswith("''"))
        self.assertIn("resume_swap", captured[1])
        encoded = captured[1].rsplit("'", 2)[-2]
        self.assertEqual(
            json.loads(base64.b64decode(encoded)),
            {"files": ["a.pdf", "b.pdf"]})
