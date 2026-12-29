import json
import pathlib
import tempfile
import unittest
from test_harness import cdp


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
