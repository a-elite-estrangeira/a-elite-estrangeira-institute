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
    spec.loader.exec_module(module)
    return module


server = load("server")
cdp = load("cdp")


class ServerTests(unittest.TestCase):
    def test_ping_and_tools(self):
        self.assertEqual(
            server.handle({"jsonrpc": "2.0", "id": 1, "method": "ping"})["result"],
            {},
        )
        tools = server.handle(
            {"jsonrpc": "2.0", "id": 2, "method": "tools/list"}
        )["result"]["tools"]
        self.assertEqual(len(tools), 46)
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


if __name__ == "__main__":
    unittest.main()
