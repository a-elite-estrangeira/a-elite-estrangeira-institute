import sys
import unittest
from unittest import mock
from test_harness import cdp, server


class ChatCatalogTests(unittest.TestCase):
    def test_select_target_by_index_and_id(self):
        candidates = [
            {"id": "a", "title": "Chat", "type": "page",
             "url": "https://muse.ai/"},
            {"id": "b", "title": "Chat", "type": "page",
             "url": "https://muse.ai/"},
            {"id": "c", "title": "Chat", "type": "page",
             "url": "https://muse.ai/"},
        ]
        self.assertEqual(
            cdp.select_target(candidates, target_index=2)[1]["id"], "c")
        self.assertEqual(
            cdp.select_target(candidates, target_id="b")[0], 1)
        with self.assertRaises(cdp.CdpError):
            cdp.select_target(candidates, target_index=3)
        with self.assertRaises(cdp.CdpError):
            cdp.select_target(candidates, target_id="missing")

    def test_catalog_target_prefers_exact_name(self):
        items = [
            {"role": "button", "name": "Chats\nOpen chat and side chats",
             "visible": True, "disabled": False, "rect": [12, 12, 36, 36]},
            {"role": "button", "name": "Side chats",
             "visible": True, "disabled": False, "rect": [13, 97, 330, 36]},
        ]
        self.assertEqual(
            cdp._catalog_target(items, "button", "side chats")["name"],
            "Side chats")

    def test_chat_catalog_expands_switcher_and_side_chats(self):
        trigger = {"name": "Chats", "rect": [12, 12, 36, 36]}
        side = {"name": "Side chats", "rect": [13, 97, 330, 36]}
        states = [
            {"trigger": trigger, "expanded": False,
             "controls": {"sideChats": None}, "sideChatsExpanded": False,
             "chats": [], "counts": {"total": 0}},
            {"trigger": trigger, "expanded": True,
             "controls": {"sideChats": side}, "sideChatsExpanded": False,
             "chats": [{"name": "Main chat", "kind": "main"}],
             "counts": {"total": 1}},
            {"trigger": trigger, "expanded": True,
             "controls": {"sideChats": side}, "sideChatsExpanded": True,
             "chats": [{"name": "Main chat", "kind": "main"}],
             "counts": {"total": 1, "main": 1, "side": 0}},
        ]

        class FakeCdp:
            target = {"index": 2, "id": "c", "url": "https://muse.ai/"}

            def __init__(self):
                self.calls = []

            def evaluate(self, _expression):
                return states.pop(0)

            def call(self, method, params):
                self.calls.append((method, params))

        fake = FakeCdp()
        with mock.patch("time.sleep", return_value=None):
            result = cdp.chat_catalog(fake)
        self.assertTrue(result["ok"])
        self.assertEqual(
            result["steps"],
            ["expand_chat_switcher", "expand_side_chats"])
        self.assertEqual(result["target"]["index"], 2)
        self.assertEqual(len(fake.calls), 6)

    def test_chat_new_refuses_nonempty_filter(self):
        chat_new = cdp.chat_new
        module = sys.modules["web_surface"]
        state = {
            "view": "list", "steps": [],
            "filter": {"search": "Main", "archived": False},
            "controls": {"newSideChat": {"rect": [1, 1, 2, 2]}},
        }
        fake = mock.Mock()
        fake.target = {"index": 0}
        with mock.patch.object(module, "chat_catalog", return_value=state):
            result = chat_new(fake)
        self.assertFalse(result["ok"])
        self.assertEqual(result["error"], "filter_not_empty")
        self.assertTrue(result["hold"])

    def test_chat_send_verifies_url_change(self):
        states = [
            {"url": "https://muse.ai/thread/new",
             "composer": {"rect": [1, 1, 10, 10], "value": ""},
             "send": None},
            {"url": "https://muse.ai/thread/new",
             "composer": {"rect": [1, 1, 10, 10], "value": "hello"},
             "send": {"name": "Send", "rect": [20, 1, 10, 10],
                      "disabled": False}},
            {"url": "https://muse.ai/thread/abc",
             "composer": {"rect": [1, 1, 10, 10], "value": ""},
             "send": None},
        ]

        class FakeCdp:
            target = {"index": 3}

            def __init__(self):
                self.calls = []

            def evaluate(self, _expression):
                return states.pop(0)

            def call(self, method, params):
                self.calls.append((method, params))

        fake = FakeCdp()
        with mock.patch("time.sleep", return_value=None):
            result = cdp.chat_send(fake, "hello")
        self.assertTrue(result["ok"])
        self.assertEqual(result["method"], "send_button")
        self.assertTrue(result["hold"])

    def test_server_chat_catalog_command_declares_target(self):
        command = server.build_cdp_command(
            "chat_catalog", env={
                "CDP_PORT": "9224",
                "CDP_URL_MATCH": "muse.ai",
                "CDP_TARGET_INDEX": "3",
            })
        self.assertIn("$env:CDP_PORT='9224'", command)
        self.assertIn("$env:CDP_TARGET_INDEX='3'", command)
        self.assertIn("'chat_catalog'", command)
        self.assertIsNone(server.validate_arguments(
            "cdp_chat_catalog",
            {"port": 9224, "url_match": "muse.ai", "target_index": 3}))
        self.assertIsNotNone(server.validate_arguments(
            "cdp_chat_catalog", {"target_index": -1}))


if __name__ == "__main__":
    unittest.main()
