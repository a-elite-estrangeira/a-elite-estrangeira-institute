import base64
import importlib.util
import io
import json
import os
import pathlib
import re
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


server = load("operator_server")
cdp = load("cdp")
catalog = load("element_catalog")
navigation = load("navigation")
database_oracle = load("database_oracle")
database_records = load("database_records")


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


def scoped_window(index, name, rect=None, child_count=1):
    return {"role": "window", "name": name, "class": "CabinetWClass",
            "rect": rect or [0, 0, 800, 600], "enabled": True,
            "offscreen": False, "runtimeId": f"w{index}",
            "childCount": child_count, "path": str(index), "index": index}


def scoped_branch(index, name, button):
    def node(role, node_name, path, children=()):
        return {"role": role, "name": node_name, "class": "", "path": path,
                "rect": [0, 0, 10, 10], "enabled": True,
                "offscreen": False, "runtimeId": f"n{path}",
                "children": list(children)}

    tree = node("window", name, str(index), [
        node("button", button, f"{index}/0")])
    tree["runtimeId"] = f"w{index}"
    return tree


class DesktopScopedTests(unittest.TestCase):
    def setUp(self):
        cdp._DESKTOP_BRANCH_CACHE.clear()
        self.directory = tempfile.TemporaryDirectory()
        self.cache_path = str(
            pathlib.Path(self.directory.name) / "cache.json")

    def tearDown(self):
        cdp._DESKTOP_BRANCH_CACHE.clear()
        self.directory.cleanup()

    def runner(self, state, act_results=()):
        calls = []
        queue = list(act_results)

        def count_nodes(tree):
            return 1 + sum(count_nodes(child)
                           for child in tree.get("children") or [])

        def run(mode, arg=""):
            calls.append((mode, arg))
            if mode == "windows":
                return {"windows": json.loads(json.dumps(state["windows"])),
                        "dead": 0}
            if mode == "branch":
                request = json.loads(arg)
                index = request["index"]
                tree = json.loads(json.dumps(state["branches"][index]))
                return {"tree": tree, "nodes": state.get(
                            "nodes", {}).get(index, count_nodes(tree)),
                        "dead": 0,
                        "truncated": state.get(
                            "truncated", {}).get(index, False),
                        "index": index}
            if mode == "branches":
                if state.get("noBatch"):
                    return {"ok": False, "error": "unknown mode branches"}
                request = json.loads(arg)
                spent = 0
                results = []
                for item in request["requests"]:
                    index = item["index"]
                    if request["budget"] - spent <= 0:
                        results.append({"index": index, "skipped": True,
                                        "truncated": True, "nodes": 0,
                                        "dead": 0})
                        continue
                    tree = json.loads(json.dumps(state["branches"][index]))
                    nodes = state.get("nodes", {}).get(
                        index, count_nodes(tree))
                    spent += nodes
                    results.append({
                        "index": index, "tree": tree, "nodes": nodes,
                        "dead": 0,
                        "truncated": state.get(
                            "truncated", {}).get(index, False)})
                return {"branches": results}
            if mode == "act_path":
                return queue.pop(0) if queue else {
                    "ok": True, "acted": True, "pattern": "invoke"}
            return {"ok": False, "error": f"unexpected mode {mode}"}

        run.calls = calls

        def branch_indices():
            indices = []
            for mode, arg in calls:
                if mode == "branch":
                    indices.append(json.loads(arg)["index"])
                elif mode == "branches":
                    indices.extend(item["index"] for item in
                                   json.loads(arg)["requests"])
            return indices

        run.branch_indices = branch_indices
        return run

    def state(self):
        return {
            "windows": [scoped_window(0, "Huge"),
                        scoped_window(1, "Downloads")],
            "branches": {0: scoped_branch(0, "Huge", "Noise"),
                         1: scoped_branch(1, "Downloads", "Rename")},
            "truncated": {0: True},
            "nodes": {0: 1500},
        }

    def test_dead_window_raw_index_shifts_branch_collection(self):
        state = {
            "windows": [scoped_window(1, "Huge"),
                        scoped_window(2, "Downloads")],
            "branches": {1: scoped_branch(1, "Huge", "Noise"),
                         2: scoped_branch(2, "Downloads", "Rename")},
            "truncated": {1: True},
            "nodes": {1: 1500},
        }
        base = self.runner(state)
        requests = []

        def run(mode, arg=""):
            if mode == "windows":
                result = base(mode, arg)
                result["dead"] = 1
                return result
            if mode == "branches":
                for item in json.loads(arg)["requests"]:
                    requests.append(item)
                    if item["runtimeId"] != f"w{item['index']}":
                        return {"branches": [{
                            "index": item["index"], "stale": True,
                            "truncated": True,
                            "error": "window changed before branch "
                                     "collection"}]}
            return base(mode, arg)

        run.calls = base.calls
        run.branch_indices = base.branch_indices
        result = cdp.desktop(
            "find", "//form[name='Downloads']//button[name='Rename']",
            runner=run, cache_path=self.cache_path)
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["total"], 1)
        self.assertEqual(result["found"][0]["name"], "Rename")
        self.assertEqual(result["found"][0]["path"], "2/0")
        self.assertEqual([item["index"] for item in requests], [2])
        branches = {item["path"]: item
                    for item in result["shadow"]["branches"]}
        self.assertEqual(sorted(branches), ["1", "2"])
        self.assertTrue(branches["1"]["truncated"])
        self.assertTrue(branches["2"]["collected"])

    def test_scoped_selector_skips_irrelevant_truncated_branch(self):
        run = self.runner(self.state())
        result = cdp.desktop(
            "find", "//window[name='Downloads']//button[name='Rename']",
            runner=run, cache_path=self.cache_path)
        self.assertTrue(result["ok"])
        self.assertEqual([item["path"] for item in result["found"]], ["1/0"])
        self.assertEqual(run.branch_indices(), [1])
        self.assertTrue(result["shadow"]["scoped"])
        self.assertEqual(result["shadow"]["stubbedBranches"], 1)
        self.assertEqual(result["shadow"]["branchCap"],
                         cdp.DESKTOP_MAX_NODES)
        self.assertEqual(result["shadow"]["maxDepth"],
                         cdp.DESKTOP_SCOPED_MAX_DEPTH)
        branches = {b["path"]: b for b in result["shadow"]["branches"]}
        self.assertTrue(branches["0"]["truncated"])
        self.assertFalse(branches["0"]["collected"])
        self.assertEqual(branches["1"]["maxDepth"],
                         cdp.DESKTOP_SCOPED_MAX_DEPTH)
        batch = [json.loads(arg) for mode, arg in run.calls
                 if mode == "branches"]
        self.assertEqual(len(batch), 1)
        self.assertEqual(batch[0]["requests"], [{
            "index": 1, "maxNodes": cdp.DESKTOP_MAX_NODES,
            "maxDepth": cdp.DESKTOP_SCOPED_MAX_DEPTH,
            "runtimeId": "w1"}])

    def test_second_equal_collection_reuses_persistent_cache(self):
        state = self.state()
        first = self.runner(state)
        result = cdp.desktop("find", "Rename", runner=first,
                             cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(sorted(first.branch_indices()), [0, 1])
        self.assertTrue(pathlib.Path(self.cache_path).exists())
        cdp._DESKTOP_BRANCH_CACHE.clear()
        second = self.runner(state)
        result = cdp.desktop("find", "Rename", runner=second,
                             cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(second.branch_indices(), [])
        self.assertEqual(result["shadow"]["cachedBranches"], 2)
        self.assertEqual(result["shadow"]["collectedBranches"], 0)

    def test_changed_branch_recollects_only_itself(self):
        state = self.state()
        cdp.desktop("find", "Rename", runner=self.runner(state),
                    cache_path=self.cache_path)
        state["windows"][1] = scoped_window(
            1, "Downloads", rect=[10, 0, 800, 600], child_count=2)
        state["branches"][1] = scoped_branch(1, "Downloads", "Renomear")
        run = self.runner(state)
        result = cdp.desktop("find", "Renomear", runner=run,
                             cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(run.branch_indices(), [1])
        self.assertEqual(result["shadow"]["cachedBranches"], 1)

    def test_truncated_irrelevant_branch_does_not_hide_target(self):
        run = self.runner(self.state())
        result = cdp.desktop("find", "Rename", runner=run,
                             cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(result["found"][0]["path"], "1/0")
        self.assertTrue(result["shadow"]["truncated"])
        batch = [json.loads(arg) for mode, arg in run.calls
                 if mode == "branches"]
        self.assertEqual(len(batch), 1)
        self.assertLessEqual(batch[0]["branchCap"],
                             cdp.DESKTOP_BRANCH_MAX_NODES)
        self.assertEqual(batch[0]["budget"], cdp.DESKTOP_MAX_NODES)
        self.assertTrue(all(
            item["maxDepth"] == cdp.DESKTOP_MAX_DEPTH
            and item["maxNodes"] == cdp.DESKTOP_BRANCH_MAX_NODES
            for item in batch[0]["requests"]))
        self.assertEqual(result["shadow"]["maxDepth"],
                         cdp.DESKTOP_MAX_DEPTH)

    def test_expired_cache_entry_is_recollected(self):
        state = self.state()
        cdp.desktop("find", "Rename", runner=self.runner(state),
                    cache_path=self.cache_path)
        stored = json.loads(pathlib.Path(self.cache_path).read_text())
        for entry in stored["branches"].values():
            entry["collectedAt"] -= cdp.DESKTOP_CACHE_TTL_DEFAULT + 60
        pathlib.Path(self.cache_path).write_text(json.dumps(stored))
        cdp._DESKTOP_BRANCH_CACHE.clear()
        run = self.runner(state)
        cdp.desktop("find", "Rename", runner=run,
                    cache_path=self.cache_path)
        self.assertEqual(sorted(run.branch_indices()), [0, 1])

    def test_act_invalidates_only_acted_branch_for_verification(self):
        state = self.state()
        cdp.desktop("find", "Rename", runner=self.runner(state),
                    cache_path=self.cache_path)
        run = self.runner(state)
        result = cdp.desktop(
            "act", "//window[name='Downloads']//button[name='Rename']",
            runner=run, cache_path=self.cache_path)
        self.assertTrue(result["ok"])
        self.assertEqual(run.branch_indices(), [1, 1])
        act_arg = json.loads(
            [arg for mode, arg in run.calls if mode == "act_path"][0])
        self.assertEqual(act_arg["runtimeId"], "n1/0")

    def test_single_branch_fallback_when_batch_unsupported(self):
        state = self.state()
        state["noBatch"] = True
        run = self.runner(state)
        result = cdp.desktop("find", "Rename", runner=run,
                             cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        singles = [json.loads(arg)["index"] for mode, arg in run.calls
                   if mode == "branch"]
        self.assertEqual(sorted(singles), [0, 1])
        caps = [json.loads(arg)["maxNodes"] for mode, arg in run.calls
                if mode == "branch"]
        self.assertTrue(all(cap <= cdp.DESKTOP_BRANCH_MAX_NODES
                            for cap in caps))

    def test_desktop_ps_scoped_modes_contract(self):
        ps = cdp.DESKTOP_PS
        for marker in ("$mode -eq 'windows'", "$mode -eq 'branch'",
                       "$mode -eq 'branches'", "$request.maxNodes",
                       "$request.maxDepth", "$item.maxNodes",
                       "$item.maxDepth", "$script:MaxDepth = 14",
                       "ConvertTo-Json -Depth 80",
                       "$request.branchCap", "$request.budget",
                       "$request.runtimeId", "childCount",
                       "$env:DESKTOP_ARG"):
            self.assertIn(marker, ps)

    def test_shallow_cache_recollects_deep_then_reuses_deep(self):
        state = self.state()
        cdp.desktop("find", "Rename", runner=self.runner(state),
                    cache_path=self.cache_path)
        run = self.runner(state)
        result = cdp.desktop(
            "find", "//window[name='Downloads']//button[name='Rename']",
            runner=run, cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(run.branch_indices(), [1])
        run = self.runner(state)
        result = cdp.desktop(
            "find", "//window[name='Downloads']//button[name='Rename']",
            runner=run, cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(run.branch_indices(), [])
        self.assertEqual(result["shadow"]["cachedBranches"], 1)

    def test_fresh_find_bypasses_cache(self):
        state = self.state()
        cdp.desktop("find", "Rename", runner=self.runner(state),
                    cache_path=self.cache_path)
        run = self.runner(state)
        result = cdp.desktop("find", "Rename", runner=run,
                             cache_path=self.cache_path, fresh=True)
        self.assertEqual(result["total"], 1)
        self.assertEqual(sorted(run.branch_indices()), [0, 1])

    def test_scoped_form_hint_reaches_deep_link_child(self):
        def node(role, name, path, children=()):
            return {"role": role, "name": name, "class": "",
                    "path": path, "rect": [0, 0, 10, 10],
                    "enabled": True, "offscreen": False,
                    "runtimeId": f"n{path}",
                    "children": list(children)}

        deep = node("hyperlink", "Jobs", "0/" + "/".join(
            ["0"] * 19))
        for depth in range(18, 0, -1):
            deep = node("group", f"level {depth}",
                        "0/" + "/".join(["0"] * depth), [deep])
        tree = node("window", "A Elite Estrangeira", "0", [
            node("listitem", "Jobs", "0/0", [deep])])
        tree["runtimeId"] = "w0"
        state = {
            "windows": [scoped_window(0, "A Elite Estrangeira"),
                        scoped_window(1, "Other")],
            "branches": {0: tree,
                         1: scoped_branch(1, "Other", "Noise")},
        }
        run = self.runner(state)
        result = cdp.desktop(
            "find",
            "//form[name='A Elite Estrangeira']//link[name='Jobs']",
            runner=run, cache_path=self.cache_path)
        self.assertEqual(result["total"], 1)
        self.assertEqual(result["found"][0]["role"], "link")
        self.assertEqual(run.branch_indices(), [0])
        batch = [json.loads(arg) for mode, arg in run.calls
                 if mode == "branches"][0]
        self.assertEqual(batch["requests"][0]["maxDepth"], 24)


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


class FakeResumeSurface:
    def __init__(self, page="home", stop=None, pdfs=(),
                 upload_ok=True, open_adds=True, dialog_opens=True,
                 close_after_open_once=False):
        self.page = page
        self.stop = stop
        self.pdfs = list(pdfs)
        self.upload_ok = upload_ok
        self.open_adds = open_adds
        self.dialog_opens = dialog_opens
        self.close_after_open_once = close_after_open_once
        self.dialog = False
        self.pending = ""
        self.calls = []

    def __call__(self, mode, text, value=None, fresh=False):
        self.calls.append((mode, text, value))
        if mode == "find":
            return self.find(text)
        if mode == "set":
            self.pending = value
            return {"ok": True, "set": True, "value": value,
                    "verified": True}
        if mode in ("act", "click"):
            return self.act(text)
        raise AssertionError(mode)

    def result(self, names):
        return {"ok": True, "total": len(names),
                "found": [{"name": name, "rect": [400, 400, 140, 32]}
                          for name in names]}

    def find(self, selector):
        if self.stop and f"name*='{self.stop}'" in selector:
            return self.result([self.stop.title()])
        if "name*='.pdf'" in selector:
            return self.result(self.pdfs if self.page == "resumes"
                               else [])
        if "Upload resume" in selector or "name='Upload'" in selector:
            return self.result(
                ["Upload resume"] if self.page == "resumes"
                and not self.dialog
                and ("button" in selector or "Upload resume" in selector)
                else [])
        if "text[name='Resumes and application data']" in selector:
            return self.result(
                ["Resumes and application data"]
                if self.page == "resumes" else [])
        if "Resumes and application data" in selector:
            return self.result(
                ["Resumes and application data"]
                if self.page in ("prefs", "resumes") else [])
        if "Preferences" in selector:
            return self.result(
                ["Preferences"] if self.page == "jobs" else [])
        if "Jobs" in selector:
            return self.result(["Jobs"] if self.page == "home" else [])
        if "container[class='Edit']" in selector:
            return self.result([""] if self.dialog else [])
        if "File name" in selector:
            return self.result(["File name:"] if self.dialog else [])
        if "name='Open'" in selector or "name='Abrir'" in selector:
            return self.result(["Open"] if self.dialog else [])
        if "name='Done'" in selector or "name='Save'" in selector:
            return self.result(
                ["Done"] if self.page == "resumes" and not self.dialog
                and "name='Done'" in selector else [])
        return self.result([])

    def act(self, selector):
        if "Upload" in selector:
            if not self.upload_ok:
                return {"ok": False, "error": "no pattern"}
            self.dialog = self.dialog_opens
        elif "name='Open'" in selector or "name='Abrir'" in selector:
            self.dialog = False
            if self.open_adds and self.pending:
                self.pdfs.append(pathlib.Path(self.pending).name)
            if self.close_after_open_once:
                self.close_after_open_once = False
                self.page = "prefs"
        elif "name='Done'" in selector:
            self.page = "prefs"
        elif "Jobs" in selector:
            self.page = "jobs"
        elif "Preferences" in selector:
            self.page = "prefs"
        elif "Resumes and application data" in selector:
            self.page = "resumes"
        return {"ok": True, "acted": True}

    def acts(self):
        return [text for mode, text, _ in self.calls if mode == "act"]


class ResumeSwapTests(unittest.TestCase):
    def make_files(self, directory, names=("first.pdf", "second.pdf")):
        paths = []
        for name in names:
            path = pathlib.Path(directory) / name
            path.write_bytes(b"%PDF-1.4 fake")
            paths.append(str(path))
        return paths

    def run_swap(self, surface, files, events, **kwargs):
        clock = [0.0]

        def sleep(seconds):
            clock[0] += seconds

        return cdp.resume_swap(
            files, desktop_fn=surface, emit_event=events.append,
            launcher=lambda: {"ok": False, "error": "no launch in test"},
            **kwargs,
            sleep=sleep, clock=lambda: clock[0],
            wait_timeout=1.0, poll_interval=0.1)

    def test_pdf_names_and_stop_marker_helpers(self):
        names = ["Resume Final.pdf", "Uploaded: old.PDF - 2026",
                 "resume final.pdf", "notes.txt", "a.pdf, b.pdf",
                 "PDF lean-2026-12-27.pdf",
                 "Download lean-2026-12-27.pdf"]
        self.assertEqual(
            cdp._resume_pdf_names(names),
            ["Resume Final.pdf", "old.PDF", "a.pdf", "b.pdf",
             "lean-2026-12-27.pdf"])
        self.assertEqual(
            cdp._resume_stop_marker(["Security Checkpoint"]),
            "checkpoint")
        self.assertEqual(
            cdp._resume_stop_marker(["Sign in to continue"]), "sign in")
        self.assertIsNone(cdp._resume_stop_marker(["Catalog in stock"]))

    def test_two_rings_emit_in_order_and_second_pushes(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory)
            surface = FakeResumeSurface(pdfs=["existing.pdf"])
            events = []
            result = self.run_swap(surface, files, events)
            self.assertTrue(result["ok"], result)
            self.assertEqual([event["ring"] for event in events], [1, 2])
            self.assertEqual(
                [event["verified"] for event in events],
                ["first.pdf", "second.pdf"])
            self.assertTrue(all(
                isinstance(event["elapsed_ms"], int) for event in events))
            self.assertEqual(result["rings"], events)
            self.assertEqual(result["attached"], "second.pdf")
            self.assertEqual(
                surface.pdfs,
                ["existing.pdf", "first.pdf", "second.pdf"])
            acts = surface.acts()
            self.assertIn("Jobs", acts[0])
            self.assertIn("Preferences", acts[1])
            self.assertIn("Resumes and application data", acts[2])
            self.assertEqual(
                sum("Upload" in act for act in acts), 2)
            self.assertEqual(
                sum("name='Open'" in act for act in acts), 2)
            self.assertEqual(result["route"], "external")
            sets = [value for mode, _, value in surface.calls
                    if mode == "set"]
            self.assertEqual(sets, files)

    def test_already_on_resumes_page_skips_navigation(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(page="resumes")
            result = self.run_swap(surface, files, [])
            self.assertTrue(result["ok"], result)
            self.assertFalse(any("Jobs" in act
                                 for act in surface.acts()))

    def test_checkpoint_stop_declared_without_acting(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(stop="checkpoint")
            events = []
            result = self.run_swap(surface, files, events)
            self.assertFalse(result["ok"])
            self.assertEqual(result["stop"], "checkpoint")
            self.assertIn("stop declared", result["error"])
            self.assertEqual(result["rings"], [])
            self.assertEqual(events, [])
            self.assertEqual(surface.acts(), [])

    def test_validation_before_touching_surface(self):
        with tempfile.TemporaryDirectory() as directory:
            good = self.make_files(directory, ("good.pdf",))[0]
            text_file = pathlib.Path(directory) / "notes.txt"
            text_file.write_bytes(b"x")
            big = pathlib.Path(directory) / "big.pdf"
            with open(big, "wb") as handle:
                handle.truncate(cdp.RESUME_MAX_BYTES)
            for files in ([], [str(text_file)], [str(big)],
                          [str(pathlib.Path(directory) / "gone.pdf")],
                          [good, str(big)]):
                surface = FakeResumeSurface()
                result = self.run_swap(surface, files, [])
                self.assertFalse(result["ok"], files)
                self.assertEqual(result["ring"], 0)
                self.assertEqual(surface.calls, [])

    def test_cli_resume_swap_validation_final_json(self):
        payload = base64.b64encode(json.dumps(
            {"files": ["/nonexistent/resume.pdf"]}).encode()).decode()
        out = io.StringIO()
        with mock.patch.object(sys, "stdout", out):
            code = cdp.main(["resume_swap", payload])
        self.assertEqual(code, 1)
        lines = out.getvalue().strip().splitlines()
        self.assertEqual(len(lines), 1)
        result = json.loads(lines[0])
        self.assertFalse(result["ok"])
        self.assertEqual(result["ring"], 0)
        self.assertEqual(result["rings"], [])

    def test_upload_failure_is_not_retried(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory)
            surface = FakeResumeSurface(page="resumes", upload_ok=False)
            result = self.run_swap(surface, files, [])
            self.assertFalse(result["ok"])
            self.assertEqual(result["ring"], 1)
            self.assertEqual(
                sum("Upload" in act for act in surface.acts()), 1)

    def test_filename_missing_retries_are_capped(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(page="resumes", open_adds=False)
            events = []
            result = self.run_swap(surface, files, events)
            self.assertFalse(result["ok"])
            self.assertEqual(result["ring"], 1)
            self.assertIn("exceeded 3 attempts", result["error"])
            self.assertEqual(events, [])
            self.assertEqual(
                sum("Upload" in act for act in surface.acts()), 3)

    def test_modal_closed_after_upload_recovers_without_reupload(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(
                page="resumes", close_after_open_once=True)
            events = []
            result = self.run_swap(surface, files, events)
            self.assertTrue(result["ok"], result)
            self.assertEqual(
                sum("Upload" in act for act in surface.acts()), 1)
            self.assertTrue(result["recoveries"])
            self.assertEqual(events[0]["verified"], "only.pdf")

    def test_already_attached_ring_is_not_repeated(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(
                page="resumes", pdfs=["only.pdf"])
            result = self.run_swap(surface, files, [])
            self.assertTrue(result["ok"], result)
            self.assertEqual(
                sum("Upload" in act for act in surface.acts()), 0)

    def test_drag_and_drop_delivers_ring(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(page="resumes")

            def drag(path, x, y):
                surface.pdfs.append(pathlib.Path(path).name)
                return {"ok": True, "to": [x, y]}

            events = []
            result = self.run_swap(
                surface, files, events, method="drop", drag_fn=drag)
            self.assertTrue(result["ok"], result)
            self.assertEqual(events[0]["method"], "drag-and-drop")
            self.assertEqual(
                sum("Upload" in act for act in surface.acts()), 0)

    def test_drag_failure_falls_back_to_dialog_declared(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(page="resumes")
            events = []
            result = self.run_swap(
                surface, files, events, method="drop",
                drag_fn=lambda path, x, y: {"ok": False,
                                            "error": "no drop"})
            self.assertTrue(result["ok"], result)
            self.assertEqual(events[0]["method"], "file-dialog")
            self.assertTrue(any(
                "drag-and-drop did not deliver" in item["reason"]
                for item in result["recoveries"]))

    def test_dialog_never_opens_caps_attempts(self):
        with tempfile.TemporaryDirectory() as directory:
            files = self.make_files(directory, ("only.pdf",))
            surface = FakeResumeSurface(
                page="resumes", dialog_opens=False)
            result = self.run_swap(surface, files, [])
            self.assertFalse(result["ok"])
            self.assertIn("exceeded 3 attempts", result["error"])
            self.assertEqual(
                sum("Upload" in act for act in surface.acts()), 3)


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



class FakeJobSurface:
    def __init__(self, jobs=(), page="home", stop=None):
        self.jobs = list(jobs)
        self.page = page
        self.stop = stop
        self.filters_modal = False
        self.current = None
        self.stage = 0
        self.calls = []
        self.applied_filters = []
        self.selected_resume = None
        self.query = None
        self.enters = 0
        self.submitted = []

    def card_name(self, job):
        tail = job.get("posted", "1 week ago")
        if job.get("applied"):
            tail += " · Applied"
        elif job.get("easy"):
            tail += " · Easy Apply"
        verified = " (Verified job)" if job.get("verified") else ""
        return (f"{job['title']}{verified} {job['company']} "
                f"{job.get('location', 'Brazil (Remote)')} "
                f"Dismiss {job['title']} job Posted {tail}")

    def stages(self, job):
        stages = [[("text", "Email address"), ("text", "Phone number"),
                   ("button", "Next")]]
        if job.get("resume_choice"):
            stages.append([
                ("text", "Resume"),
                ("radiobutton",
                 "kaua-silbershlach-parodes-resume-lean-2026-12-20.pdf"),
                ("radiobutton",
                 "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf"),
                ("button", job.get("advance_label", "Next"))])
        if job.get("questions"):
            stages.append(
                [("text", question) for question in job["questions"]]
                + [("button", "Review")])
        elif job.get("question"):
            stages.append([("text", job["question"]),
                           ("button", "Next")])
        stages.append([("button", "Review")])
        stages.append([("text", "Review your application"),
                       ("button", "Submit application")])
        return stages

    def elements(self):
        if self.stop:
            return [("text", "Security Checkpoint"),
                    ("button", "Sign in")]
        if self.page == "home":
            return [("link", "Jobs"), ("link", "Home")]
        if self.page == "jobs":
            return [("link", "Jobs"),
                    ("text", "Describe the job you want")]
        if self.page == "confirm":
            return [("text", "Application sent"), ("button", "Done")]
        elements = [
            ("link", "Job tracker"),
            ("text", "Describe the job you want"),
            ("text", "22 results"),
            ("button", "All filters"),
            ("button", "Filter by Date posted"),
            ("checkbox", "Filter by Easy Apply"),
            ("text", "Easy Apply"),
            ("button", "Filter by Workplace type"),
            ("button", "Filter by Experience level"),
            ("button", "Filter by Employment type"),
            ("button", "Location Brazil"),
        ]
        if "Past week" in self.applied_filters:
            elements.append(("button", "Filter by Past week"))
        if "Past month" in self.applied_filters:
            elements.append(("button", "Filter by Past month"))
        if "Senior" in self.applied_filters:
            elements.append(("button", "Filter by Senior"))
        elements += [("button", self.card_name(job)) for job in self.jobs]
        if self.filters_modal:
            elements += [
                ("text", "Jobs filters"),
                ("radiobutton", "Past month"),
                ("radiobutton", "Past week"),
                ("radiobutton", "Past 24 hours"),
                ("button", "Easy Apply"),
                ("button", "Under 10 applicants"),
                ("checkbox", "Remote"), ("checkbox", "Hybrid"),
                ("checkbox", "On-site"),
                ("checkbox", "Entry-level"), ("checkbox", "Senior"),
                ("checkbox", "Manager"), ("checkbox", "Director"),
                ("checkbox", "Executive"),
                ("checkbox", "Part-time"), ("checkbox", "Contract"),
                ("checkbox", "Internship"), ("checkbox", "Full-time"),
                ("checkbox", "Volunteer"),
                ("button", "Reset"), ("link", "Show results"),
            ]
        if self.page == "detail" and self.current is not None:
            job = self.jobs[self.current]
            elements.append(("text", job["title"]))
            elements.append(("text", job["company"]))
            if job.get("applied"):
                elements.append(("button", "Applied"))
            elif job.get("continue_link"):
                elements.append(("link", "Continue"))
                elements.append(
                    ("text", "You last modified this application "
                             "40 minutes ago"))
            elif job.get("easy"):
                elements.append(("button", "Easy Apply"))
            else:
                elements.append(("link", "Apply on company website"))
        if self.page == "apply" and self.current is not None:
            job = self.jobs[self.current]
            stages = self.stages(job)
            elements.append(("button", "Dismiss"))
            elements.append(
                ("text", f"{self.stage + 1}/{len(stages)} pages"))
            elements += stages[self.stage]
        if self.page == "tracker":
            applied = sum(1 for job in self.jobs if job.get("applied"))
            elements = [("text", "Job tracker"),
                        ("button", "Saved · 1"),
                        ("button", f"Applied · {applied}")]
        return elements

    def match(self, selector):
        role_only = re.search(r"//(\w+)$", selector)
        if role_only:
            return [item for item in self.elements()
                    if item[0] == role_only.group(1)]
        found = re.findall(
            r"//(\w+|\*)\[name(\*?)='([^']*)'\]", selector)
        if not found:
            return []
        role, contains, name = found[-1]
        return [item for item in self.elements()
                if (role == "*" or item[0] == role)
                and (name.lower() in item[1].lower() if contains
                     else item[1] == name)]

    def __call__(self, mode, text, value=None, fresh=False):
        self.calls.append((mode, text, value))
        if mode == "enter":
            self.enters += 1
            if self.page in ("jobs", "results", "detail"):
                self.page = "results"
            return {"ok": True, "pressed": "enter"}
        if mode == "find":
            found = self.match(text)
            return {"ok": True, "total": len(found),
                    "ambiguous": len(found) > 1,
                    "found": [{"name": name, "rect": [0, 0, 10, 10],
                               "checked": (self.selected_resume == name
                                           if name.endswith(".pdf")
                                           else None)}
                              for _, name in found]}
        if mode == "set":
            if not self.match(text):
                return {"ok": False, "error": "not found"}
            self.query = value
            return {"ok": True, "set": True, "value": value,
                    "verified": True}
        if mode in ("act", "click"):
            if "//text[name='Easy Apply']" in text:
                return {"ok": False, "error": "no pattern on text"}
            found = self.match(text)
            if not found:
                return {"ok": False, "error": "not found"}
            self.act(found[0][1], mode)
            return {"ok": True, "acted": {"name": found[0][1]}}
        raise AssertionError(mode)

    def act(self, name, mode="act"):
        if name == "Job tracker":
            self.page = "tracker"
        elif name == "Jobs":
            self.page = "jobs"
        elif name == "All filters":
            self.filters_modal = True
        elif name == "Show results":
            self.filters_modal = False
            self.page = "results"
        elif name in ("Past week", "Past 24 hours", "Past month",
                      "Remote", "Hybrid", "On-site", "Senior",
                      "Manager", "Entry-level", "Director",
                      "Executive", "Full-time", "Contract",
                      "Part-time", "Internship", "Volunteer",
                      "Filter by Easy Apply", "Under 10 applicants"):
            self.applied_filters.append(name)
        elif name == "Easy Apply" and self.filters_modal:
            self.applied_filters.append(name)
        elif " Dismiss " in name:
            for position, job in enumerate(self.jobs):
                if name.startswith(job["title"]):
                    self.current = position
                    self.page = "detail"
                    break
        elif name == "Easy Apply" and self.page == "detail":
            self.page = "apply"
            self.stage = 0
            self.selected_resume = None
        elif name == "Continue" and self.page == "detail":
            self.page = "apply"
            self.stage = 0
            self.selected_resume = None
        elif name in ("Next", "Review") or "next step" in name.lower():
            job = self.jobs[self.current]
            if (job.get("resume_choice") and self.stage == 1
                    and not self.selected_resume):
                return
            self.stage += 1
        elif name == "Submit application":
            job = self.jobs[self.current]
            self.submitted.append(job["title"])
            if job.get("confirm", True):
                job["applied"] = True
                self.page = "confirm"
            else:
                self.page = "detail"
        elif name in ("Dismiss", "Close", "Discard"):
            self.page = "results"
            self.current = None
        elif name == "Done":
            self.page = "results"
            self.current = None
        elif name.endswith(".pdf"):
            job = self.jobs[self.current]
            if job.get("resume_click_only") and mode != "click":
                return
            self.selected_resume = name

    def acts(self):
        return [text for mode, text, _ in self.calls if mode == "act"]


class JobSearchTests(unittest.TestCase):
    def run_search(self, surface, payload, events=None, **kwargs):
        clock = [0.0]

        def sleep(seconds):
            clock[0] += seconds

        return cdp.job_search(
            payload, desktop_fn=surface,
            emit_event=(events.append if events is not None
                        else lambda event: None),
            launcher=lambda: {"ok": False, "error": "no launch in test"},
            sleep=sleep, clock=lambda: clock[0],
            wall_clock=lambda: "2026-12-27T15:40:00-0300",
            wait_timeout=0.3, poll_interval=0.05, **kwargs)

    def payload(self, **overrides):
        payload = {
            "query": "Elixir Phoenix developer remote",
            "location": "Brazil",
            "filters": {"date_posted": "past_week",
                        "experience_level": ["senior"],
                        "job_type": ["full_time"],
                        "remote": ["remote"], "easy_apply": True,
                        "sort_by": "most_recent"},
            "limit": 10, "apply": True, "max_applications": 10,
        }
        payload.update(overrides)
        return payload

    def test_snapshot_desktop_fn_find_act_set(self):
        calls = []

        def runner(mode, arg):
            calls.append((mode, arg))
            if mode == "snapshot":
                return {"ok": True, "nodes": [
                    {"role": "checkbox", "name": "Senior", "class": "",
                     "rect": [0, 0, 10, 10], "enabled": True,
                     "offscreen": False},
                    {"role": "edit", "name": "Describe the job you want",
                     "class": "", "rect": [0, 0, 10, 10],
                     "enabled": True, "offscreen": False},
                    {"role": "button", "name": "All filters", "class": "",
                     "rect": [0, 0, 10, 10], "enabled": True,
                     "offscreen": False}]}
            if mode in ("act_name", "click_xy"):
                return {"ok": True, "acted": True, "pattern": "toggle"}
            if mode == "set_name":
                return {"ok": True, "set": True, "acted": True,
                        "value": "Elixir", "verified": True}
            return {"ok": True}

        fn = cdp._job_desktop_fn(runner)
        found = fn("find", "//form[name*='LinkedIn - Brave']"
                           "//checkbox[name='Senior']")
        self.assertEqual(found["total"], 1)
        acted = fn("act", "//form[name*='LinkedIn - Brave']"
                          "//checkbox[name='Senior']")
        self.assertTrue(acted["ok"])
        self.assertEqual(acted["acted"]["name"], "Senior")
        set_result = fn(
            "set", "//form[name*='LinkedIn - Brave']"
                   "//text[name='Describe the job you want']",
            value="Elixir")
        self.assertTrue(set_result["verified"])
        modes = [mode for mode, _ in calls]
        self.assertEqual(modes.count("snapshot"), 1)

    def test_validate_job_search_allowlist_and_caps(self):
        config = cdp.validate_job_search(
            {"query": "Elixir", "apply": True})
        self.assertTrue(config["filters"]["easy_apply"])
        self.assertEqual(config["max_applications"], 10)
        self.assertEqual(config["limit"], 25)
        for payload in (
                {"query": ""}, {"query": "x", "shell": "id"},
                {"query": "x", "limit": 0}, {"query": "x", "limit": 51},
                {"query": "x", "max_applications": 11},
                {"query": "x", "max_applications": 0},
                {"query": "x", "phase": "submit_all"},
                {"query": "x", "apply": "yes"},
                {"query": "x", "filters": {"salary": "high"}},
                {"query": "x", "filters": {"remote": ["moon"]}},
                {"query": "x", "filters": {"experience_level": ["guru"]}},
                {"query": "x", "filters": {"easy_apply": "yes"}},
                {"query": "x" * 121}):
            with self.assertRaises(ValueError, msg=str(payload)):
                cdp.validate_job_search(payload)
        surface = FakeJobSurface()
        result = self.run_search(surface, {"query": "x", "limit": 99})
        self.assertFalse(result["ok"])
        self.assertEqual(surface.calls, [])

    def test_parse_real_card_buttons_and_match(self):
        names = [
            "Backend Engineer (Elixir) (Verified job) BairesDev "
            "Brazil (Remote) Dismiss Backend Engineer (Elixir) job "
            "Posted 3 weeks ago",
            "Senior Elixir Engineer (Verified job) BairesDev "
            "Brazil (Remote) Dismiss Senior Elixir Engineer job "
            "Posted 4 days ago · Be an early applicant",
            "Full-Stack Elixir+React BairesDev Brazil (Remote) "
            "Dismiss Full-Stack Elixir+React job Posted 2 weeks ago",
            "Software Engineer Sênior Creditas São Paulo (Remote) "
            "Dismiss Software Engineer Sênior job Posted 1 week ago "
            "· Easy Apply",
            "Acme Rust Security Engineer Brazil (Remote) "
            "Dismiss Rust Security Engineer job Posted 2 days ago "
            "· Easy Apply",
            "22 results", "All filters",
            "Senior Elixir Phoenix Engineer\nAcme\nBrazil (Remote)\n"
            "2 days ago\nEasy Apply",
        ]
        cards = cdp.parse_job_cards(names)
        self.assertEqual(
            [(card["title"], card["company"], card["location"])
             for card in cards[:5]],
            [("Backend Engineer (Elixir)", "BairesDev", "Brazil (Remote)"),
             ("Senior Elixir Engineer", "BairesDev", "Brazil (Remote)"),
             ("Full-Stack Elixir+React", "BairesDev", "Brazil (Remote)"),
             ("Software Engineer Sênior", "Creditas",
              "São Paulo (Remote)"),
             ("Rust Security Engineer", "Acme", "Brazil (Remote)")])
        self.assertTrue(cards[0]["verified"])
        self.assertTrue(cards[3]["easy_apply"])
        self.assertEqual(cards[3]["posted"], "1 week ago")
        match = cdp.match_job(cards[5], cdp.JOB_PROFILE_TERMS)
        self.assertEqual(match["matched_terms"],
                         ["elixir", "phoenix", "remote"])
        self.assertEqual(match["score"], 3)

    def test_full_run_rings_apply_question_and_unverified(self):
        jobs = [
            {"title": "Elixir Phoenix Rust Security Engineer",
             "company": "Creditas", "easy": True,
             "resume_choice": True, "confirm": True},
            {"title": "Elixir Phoenix Engineer", "company": "BairesDev",
             "easy": False, "verified": True},
            {"title": "Elixir Engineer", "company": "Gamma",
             "easy": True,
             "question": "What is your expected salary?"},
            {"title": "Rust Engineer", "company": "Delta",
             "easy": True, "confirm": False},
        ]
        surface = FakeJobSurface(jobs)
        events = []
        result = self.run_search(surface, self.payload(), events)
        self.assertTrue(result["ok"], result)
        self.assertEqual(
            [event["ring"] for event in events
             if event["ring"] != "apply_stage"],
            ["configure_filters", "search", "collect",
             "apply", "apply", "apply"])
        stage_events = [event for event in events
                        if event["ring"] == "apply_stage"]
        self.assertTrue(stage_events)
        self.assertEqual(stage_events[0]["label"], "1/4")
        self.assertIn("2/4", [event["label"]
                              for event in stage_events])
        self.assertEqual(result["tracker"], {})
        self.assertEqual(surface.query,
                         "Elixir Phoenix developer remote")
        self.assertGreaterEqual(surface.enters, 1)
        for name in ("Past week", "Remote", "Senior", "Full-time",
                     "Easy Apply"):
            self.assertIn(name, surface.applied_filters)
        configure = events[0]
        self.assertTrue(configure["modal_open"])
        self.assertIn("sort_by",
                      [item["filter"] for item in configure["missing"]])
        self.assertEqual(events[1]["results_count"], 22)
        self.assertEqual(result["count"], 4)
        self.assertEqual(
            [item["status"] for item in result["applications"]],
            ["sent", "skipped_not_easy_apply", "pending_question"])
        self.assertEqual(result["sent_count"], 1)
        sent = result["applications"][0]
        self.assertTrue(sent["verified"])
        self.assertEqual(
            [entry["label"] for entry in sent["stages"]],
            ["1/4", "2/4", "3/4", "4/4"])
        self.assertEqual(sent["stage"], 4)
        self.assertEqual(sent["stage_total"], 4)
        self.assertEqual(sent["submitted_at"], "2026-12-27T15:40:00-0300")
        self.assertEqual(
            sent["resume_used"],
            "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf")
        blocked = result["applications"][2]
        self.assertIn("expected salary", blocked["question"])
        self.assertEqual(blocked["pending_question"],
                         blocked["question"])
        self.assertNotIn("Elixir Engineer", surface.submitted)

    def test_resume_advance_recovers_click_only_and_label_variant(self):
        jobs = [{"title": "Elixir Engineer", "company": "Acme",
                 "easy": True, "resume_choice": True,
                 "resume_click_only": True,
                 "advance_label": "Continue to next step",
                 "question": "How many years of work experience "
                             "do you have with Python "
                             "(Programming Language)?",
                 "confirm": True}]
        surface = FakeJobSurface(jobs, page="results")
        result = self.run_search(surface, self.payload())
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["sent_count"], 1)
        application = result["applications"][0]
        self.assertEqual(application["status"], "sent")
        self.assertIn("Submit application",
                      application["modal_controls"])
        self.assertIn("years:python=5",
                      application["answers_used"])

    def test_continue_link_beats_easy_apply_chip_text(self):
        jobs = [{"title": "Software Engineer (Elixir)",
                 "company": "Alchemy Global Talent Solutions",
                 "easy": True, "continue_link": True,
                 "resume_choice": True, "confirm": True}]
        surface = FakeJobSurface(jobs, page="results")
        result = self.run_search(surface, self.payload())
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["sent_count"], 1)
        self.assertEqual(result["applications"][0]["status"], "sent")
        self.assertEqual(
            result["applications"][0]["resume_used"],
            "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf")

    def test_all_stage_questions_answered_before_advance(self):
        jobs = [{"title": "Software Engineer (Elixir)",
                 "company": "Alchemy Global Talent Solutions",
                 "easy": True, "continue_link": True,
                 "resume_choice": True, "confirm": True,
                 "questions": [
                     "How many years of work experience do you have "
                     "with SQL?",
                     "How many years of work experience do you have "
                     "with Python (Programming Language)?"]}]
        surface = FakeJobSurface(jobs, page="results")
        result = self.run_search(surface, self.payload())
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["sent_count"], 1)
        answers = result["applications"][0]["answers_used"]
        self.assertIn("years:sql=5", answers)
        self.assertIn("years:python=5", answers)

    def test_database_profile_answer_and_record(self):
        calls = []

        def database(action, payload):
            calls.append((action, payload))
            if action == "profile_answers":
                return {"ok": True, "elapsed_ms": 3, "answers": [{
                    "question_type": "years_experience",
                    "skill": "python", "answer_text": "7",
                    "basis": "declared database history"}]}
            return {"ok": True, "elapsed_ms": 4}

        jobs = [{"title": "Elixir Engineer", "company": "Acme",
                 "easy": True, "resume_choice": True,
                 "question": "How many years of work experience "
                             "do you have with Python "
                             "(Programming Language)?",
                 "confirm": True}]
        result = self.run_search(
            FakeJobSurface(jobs), self.payload(),
            database_fn=database)
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["database"]["profile_answers"], 1)
        self.assertEqual(result["database"]["recorded"], 1)
        application = result["applications"][0]
        self.assertIn("years:python=7", application["answers_used"])
        self.assertEqual(application["answers_detail"][0]["source"],
                         "database")
        self.assertEqual(application["answers_detail"][0]["basis"],
                         "declared database history")
        self.assertEqual([action for action, _ in calls],
                         ["profile_answers", "record_application",
                          "record_tracker"])
        sql = cdp._database_application_sql(application)
        self.assertIn("years_experience", sql)
        self.assertIn("'7'", sql)
        self.assertNotIn("phone", sql.lower())

    def test_database_failure_keeps_application_ring(self):
        def database(action, payload):
            return {"ok": False, "error": "database unavailable"}

        jobs = [{"title": "Elixir Engineer", "company": "Acme",
                 "easy": True, "confirm": True}]
        result = self.run_search(
            FakeJobSurface(jobs), self.payload(),
            database_fn=database)
        self.assertTrue(result["ok"], result)
        self.assertEqual(result["sent_count"], 1)
        self.assertFalse(
            result["applications"][0]["database_recorded"])
        self.assertEqual(len(result["database"]["errors"]), 3)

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
        self.assertEqual(len(tables), 24)
        for name in ("job_application", "profile_answer",
                     "navigation_event", "institute_log_event",
                     "security_kpi_event", "dwb_scan", "course_page"):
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
        self.assertEqual(result["tables_expected"], 24)
        self.assertEqual(result["tables_present"], 24)
        self.assertEqual(len(result["created"]), 24)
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


if __name__ == "__main__":
    unittest.main()
