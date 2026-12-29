import base64
import io
import json
import pathlib
import sys
import tempfile
import unittest
from unittest import mock
from test_harness import catalog, cdp, server


class ServerTests(unittest.TestCase):
    def test_ping_and_tools(self):
        self.assertEqual(
            server.handle({"jsonrpc": "2.0", "id": 1, "method": "ping"})["result"],
            {},
        )
        tools = server.handle(
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}
        )["result"]["tools"]
        self.assertEqual(len(tools), 50)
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

    def test_shadow_tree_branch_update_keeps_other_rings(self):
        shadow = catalog.ShadowTree(self.tree())
        button = "//button[name='Rename']"
        self.assertEqual(len(shadow.query(button)), 1)
        shadow.update_branch([0, 1], {"type": "listitem", "name": "c.txt",
                                      "children": [{"type": "text",
                                                    "name": "c.txt"}]})
        self.assertEqual(shadow.query("//listitem[name='b.txt']"), [])
        self.assertEqual(
            len(shadow.query("//listitem[name='c.txt']")), 1)
        self.assertEqual(len(shadow.query(button)), 1)
        self.assertEqual(shadow.hits, 1)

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
