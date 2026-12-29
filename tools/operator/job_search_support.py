import re
from test_harness import cdp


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


class JobSearchBase:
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
