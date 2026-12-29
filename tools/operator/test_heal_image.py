import pathlib
import tempfile
import unittest
from unittest import mock
from test_harness import cdp, server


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

    def test_heal_image_act_refuses_twin_and_clicks_confident(self):
        with tempfile.TemporaryDirectory() as directory:
            template_path = str(pathlib.Path(directory) / "t.png")
            screen_path = str(pathlib.Path(directory) / "s.png")
            self.write_png(template_path, 4, 4, bytearray([255] * 16))
            width, height, pixels = self.screen_with_twins([4, 24])
            self.write_png(screen_path, width, height, pixels)
            clicks = []
            result = cdp.heal_image_act(
                template_path, clicks.append, top_n=3,
                screen_path=screen_path)
            self.assertFalse(result["ok"])
            self.assertFalse(result["acted"])
            self.assertTrue(result["refused"])
            self.assertTrue(result["ambiguous"])
            self.assertEqual(clicks, [])
            declared = cdp.heal_image(template_path, top_n=3,
                                      screen_path=screen_path)
            self.assertTrue(declared["ok"])
            self.assertFalse(declared["actionable"])
            self.assertIsNotNone(declared["actionRefusal"])
            width, height, pixels = self.screen_with_twins([4])
            self.write_png(screen_path, width, height, pixels)
            result = cdp.heal_image_act(
                template_path, clicks.append, top_n=3,
                screen_path=screen_path)
            self.assertTrue(result["ok"])
            self.assertTrue(result["acted"])
            self.assertEqual(clicks, [[6, 6]])
            self.write_png(screen_path, width, height,
                           bytearray(width * height))
            result = cdp.heal_image_act(
                template_path, clicks.append, top_n=3,
                screen_path=screen_path)
            self.assertTrue(result["refused"])
            self.assertEqual(clicks, [[6, 6]])

    def test_heal_image_top_n_validation_and_server(self):
        parsed = cdp._validate_args("heal_image", [str(pathlib.Path(tempfile.gettempdir()) / "x.png"), "3"])
        self.assertEqual(parsed["top_n"], 3)
        with self.assertRaises(ValueError):
            cdp._validate_args("heal_image", [str(pathlib.Path(tempfile.gettempdir()) / "x.png"), "0"])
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
