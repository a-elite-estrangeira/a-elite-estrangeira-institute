import unittest
from test_harness import cdp
from job_search_support import FakeJobSurface, JobSearchBase


class JobSearchTests(JobSearchBase, unittest.TestCase):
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
