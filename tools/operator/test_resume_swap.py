import base64
import io
import json
import pathlib
import sys
import tempfile
import unittest
from unittest import mock
from test_harness import cdp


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
