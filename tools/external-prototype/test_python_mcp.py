import base64
import importlib.util
import io
import json
import pathlib
import sys
import tempfile
import unittest
from unittest import mock

HERE = pathlib.Path(__file__).parent


def load(name):
    spec = importlib.util.spec_from_file_location(name, HERE / f"{name}.py")
    module = importlib.util.module_from_spec(spec)
    sys.modules[name] = module
    spec.loader.exec_module(module)
    return module


server = load("server")
cdp = load("cdp")
catalog = load("element_catalog")


class ServerTests(unittest.TestCase):
    def test_ping_and_tools(self):
        self.assertEqual(
            server.handle({"jsonrpc": "2.0", "id": 1, "method": "ping"})["result"],
            {},
        )
        tools = server.handle(
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}
        )["result"]["tools"]
        self.assertEqual(len(tools), 47)
        self.assertTrue(all("properties" in t["inputSchema"] for t in tools))

    def test_notification_no_execute(self):
        with mock.patch.object(server, "call_agent") as call:
            self.assertIsNone(
                server.handle(
                    {
                        "jsonrpc": "2.0",
                        "method": "tools/call",
                        "params": {
                            "name": "execute_command",
                            "arguments": {"command": "x"},
                        },
                    }
                )
            )
            call.assert_not_called()

    def test_bad_params_and_schema(self):
        self.assertEqual(
            server.handle({"id": 1, "method": "tools/call", "params": []})["error"][
                "code"
            ],
            -32602,
        )
        self.assertEqual(
            server.handle(
                {
                    "id": 1,
                    "method": "tools/call",
                    "params": {
                        "name": "cdp_click",
                        "arguments": {"selector": "a", "extra": 1},
                    },
                }
            )["error"]["code"],
            -32602,
        )

    def test_quoting(self):
        cmd = server.build_cdp_command("click", "'; evil; '")
        self.assertIn("''; evil; ''", cmd)

    def test_framing_malformed_continues(self):
        data = b'not-json\n{"jsonrpc":"2.0","id":7,"method":"ping"}\n'

        class FakeIn:
            buffer = io.BytesIO(data)

        class FakeOut:
            def __init__(self):
                self.buffer = io.BytesIO()

        fake = FakeOut()
        with mock.patch.object(sys, "stdin", FakeIn()), mock.patch.object(
            sys, "stdout", fake
        ):
            server.main()
        lines = fake.buffer.getvalue().decode().strip().splitlines()
        self.assertEqual(json.loads(lines[0])["error"]["code"], -32700)
        self.assertEqual(json.loads(lines[1])["id"], 7)


class CdpTests(unittest.TestCase):
    def test_cli_validation(self):
        self.assertEqual(cdp.main(["--help"]), 0)
        self.assertEqual(cdp.main(["bogus"]), 2)
        self.assertEqual(cdp.main(["click"]), 2)

    def test_png_validation(self):
        png = base64.b64encode(b"\x89PNG\r\n\x1a\nabc").decode()
        with tempfile.TemporaryDirectory() as directory:
            path = str(pathlib.Path(directory) / "x.png")
            result = cdp._write_png(path, png)
            self.assertTrue(result["saved"])
            with self.assertRaises(Exception):
                cdp._write_png(path, base64.b64encode(b"bad").decode())

    def test_caps(self):
        self.assertTrue(cdp._cap_str("x" * 100, 10).endswith("[truncated]"))
        self.assertIsInstance(cdp._cap_log_value({"a": "x" * 10000}), dict)

    def test_exception_details(self):
        obj = cdp.Cdp.__new__(cdp.Cdp)
        with mock.patch.object(
            cdp.Cdp,
            "call",
            return_value={
                "result": {"exceptionDetails": {"text": "boom", "lineNumber": 1}}
            },
        ):
            with self.assertRaises(cdp.CdpError):
                obj.evaluate("throw 1")


class SelectorTests(unittest.TestCase):
    def tree(self):
        return {
            "type": "form", "name": "Downloads",
            "children": [
                {"type": "list", "name": "files", "children": [
                    {"type": "listitem", "name": "a.txt", "children": [
                        {"type": "text", "name": "a.txt"}]},
                    {"type": "listitem", "name": "b.txt", "children": [
                        {"type": "text", "name": "b.txt"}]},
                ]},
                {"type": "button", "name": "Rename"},
            ],
        }

    def test_selector_axes_and_predicates(self):
        root = self.tree()
        found = catalog.select_elements(root, "//listitem[name='b.txt']/child::text")
        self.assertEqual([n["name"] for n in found], ["b.txt"])
        found = catalog.select_elements(
            root, "//listitem[name='a.txt']/following-sibling::listitem")
        self.assertEqual([n["name"] for n in found], ["b.txt"])
        found = catalog.select_elements(root, "//text[name*='B.TXT']/ancestor::form")
        self.assertEqual([n["name"] for n in found], ["Downloads"])
        with self.assertRaises(ValueError):
            catalog.parse_selector("//bogus-axis::button")

    def test_shadow_tree_cache_and_invalidation(self):
        shadow = catalog.ShadowTree(self.tree())
        selector = "//button[name='Rename']"
        self.assertEqual(len(shadow.query(selector)), 1)
        self.assertEqual(len(shadow.query(selector)), 1)
        self.assertEqual((shadow.misses, shadow.hits), (1, 1))
        renamed = self.tree()
        renamed["children"][1]["name"] = "Renomear"
        shadow.update(renamed)
        self.assertEqual(shadow.query(selector), [])
        self.assertEqual(len(shadow.query("//button[name='Renomear']")), 1)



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
            if mode == "act_path":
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
            ["tree", "act_path", "tree", "act_path", "tree"])

    def test_desktop_act_no_pattern_does_not_retry(self):
        run = self.runner(act_results=[
            {"ok": False, "acted": False, "dead": False, "stale": False}])
        result = cdp.desktop("act", "Rename", runner=run)
        self.assertFalse(result["ok"])
        self.assertEqual(result["attempts"], 1)
        self.assertTrue(result["ambiguous"])


class SurfaceRenameTests(unittest.TestCase):
    def test_surface_ps_rename_recovery_contract(self):
        ps = cdp.SURFACE_PS
        self.assertIn(
            f"$MaxRenameAttempts = {cdp.SURFACE_RENAME_MAX_ATTEMPTS}", ps)
        for marker in ("function EnsureWindow", "OpenFolderWindow $true",
                       "focus disputed before typing",
                       "already verified on disk",
                       "element died while selecting",
                       "adopted existing window left open",
                       "recoveries"):
            self.assertIn(marker, ps)

    def test_surface_run_planning_rejects_rename_before_open(self):
        def runner(steps):
            raise AssertionError("runner must not be called")

        result = cdp.surface_run(
            [{"action": "rename", "from": "a.txt", "to": "b.txt"}],
            runner=runner)
        self.assertFalse(result["ok"])
        self.assertEqual(result["phases"][0]["phase"], "Planning")
        self.assertEqual(result["phases"][0]["status"], "failed")

    def test_surface_run_phases_and_consistency_check(self):
        steps = [
            {"action": "open_folder", "folder": "Downloads"},
            {"action": "create_text_document", "name": "a.txt"},
            {"action": "rename", "from": "current", "to": "b.txt"},
            {"action": "close_window"},
        ]
        good = {"ok": True, "final": "b.txt", "folder": "Downloads",
                "steps": [
                    {"action": "open_folder", "ok": True, "attempts": 1},
                    {"action": "create_text_document", "ok": True,
                     "attempts": 1},
                    {"action": "rename", "ok": True, "attempts": 2,
                     "recoveries": ["attempt 1: element died"]},
                    {"action": "close_window", "ok": True, "attempts": 1},
                ]}
        result = cdp.surface_run(steps, runner=lambda _: dict(good))
        self.assertTrue(result["ok"])
        self.assertEqual(
            [phase["phase"] for phase in result["phases"]],
            list(cdp.PHASES))
        analysis = result["phases"][3]
        self.assertEqual(analysis["renameAttempts"], 2)
        self.assertEqual(analysis["recoveries"], 1)
        bad = dict(good)
        bad["steps"] = [dict(step) for step in good["steps"]]
        bad["steps"][2]["ok"] = False
        result = cdp.surface_run(steps, runner=lambda _: bad)
        self.assertFalse(result["ok"])
        self.assertFalse(result["phases"][3]["consistent"])


class HealImageRankingTests(unittest.TestCase):
    def write_png(self, path, width, height, pixels):
        import struct
        import zlib

        def chunk(kind, data):
            return (struct.pack(">I", len(data)) + kind + data
                    + struct.pack(">I", zlib.crc32(kind + data) & 0xFFFFFFFF))

        raw = b"".join(
            b"\x00" + bytes(pixels[y * width:(y + 1) * width])
            for y in range(height))
        png = (b"\x89PNG\r\n\x1a\n"
               + chunk(b"IHDR", struct.pack(">IIBBBBB", width, height,
                                            8, 0, 0, 0, 0))
               + chunk(b"IDAT", zlib.compress(raw))
               + chunk(b"IEND", b""))
        pathlib.Path(path).write_bytes(png)

    def screen_with_twins(self, twins):
        width, height = 40, 20
        pixels = bytearray(width * height)
        for origin_x in twins:
            for y in range(4, 8):
                for x in range(origin_x, origin_x + 4):
                    pixels[y * width + x] = 255
        return width, height, pixels

    def test_rank_template_matches_tie_and_suppression(self):
        width, height, pixels = self.screen_with_twins([4, 24])
        template = bytearray([255] * 16)
        candidates = cdp.rank_template_matches(
            pixels, width, height, template, 4, 4, top_n=5)
        self.assertEqual([c["score"] for c in candidates[:2]], [1.0, 1.0])
        self.assertEqual(
            sorted(c["rect"][0] for c in candidates[:2]), [4, 24])
        self.assertEqual(cdp.rank_template_matches(
            pixels, width, height, template, 41, 4), [])

    def test_heal_image_declares_ambiguity(self):
        with tempfile.TemporaryDirectory() as directory:
            template_path = str(pathlib.Path(directory) / "t.png")
            screen_path = str(pathlib.Path(directory) / "s.png")
            self.write_png(template_path, 4, 4, bytearray([255] * 16))
            width, height, pixels = self.screen_with_twins([4, 24])
            self.write_png(screen_path, width, height, pixels)
            result = cdp.heal_image(template_path, top_n=3,
                                    screen_path=screen_path)
            self.assertTrue(result["ok"])
            self.assertTrue(result["ambiguous"])
            self.assertFalse(result["confident"])
            self.assertEqual(result["tieMargin"], 0.0)
            self.assertGreaterEqual(len(result["candidates"]), 2)
            width, height, pixels = self.screen_with_twins([4])
            self.write_png(screen_path, width, height, pixels)
            result = cdp.heal_image(template_path, top_n=3,
                                    screen_path=screen_path)
            self.assertTrue(result["ok"])
            self.assertFalse(result["ambiguous"])
            self.assertTrue(result["confident"])

    def test_heal_image_top_n_validation_and_server(self):
        parsed = cdp._validate_args("heal_image", ["/tmp/x.png", "3"])
        self.assertEqual(parsed["top_n"], 3)
        with self.assertRaises(ValueError):
            cdp._validate_args("heal_image", ["/tmp/x.png", "0"])
        captured = {}

        def fake_call(tool, arguments):
            captured.update(arguments)
            return "{}", False

        with mock.patch.object(server, "call_agent", fake_call):
            response = server.handle({
                "jsonrpc": "2.0", "id": 1, "method": "tools/call",
                "params": {"name": "cdp_heal_image",
                           "arguments": {"path": "t.png", "top_n": 3}}})
        self.assertFalse(response["result"]["isError"])
        self.assertIn("'3'", captured["command"])
        response = server.handle({
            "jsonrpc": "2.0", "id": 2, "method": "tools/call",
            "params": {"name": "cdp_heal_image",
                       "arguments": {"path": "t.png", "top_n": 99}}})
        self.assertEqual(response["error"]["code"], -32602)


if __name__ == "__main__":
    unittest.main()
