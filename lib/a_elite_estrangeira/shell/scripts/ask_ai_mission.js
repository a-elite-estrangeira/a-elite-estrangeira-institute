  var surfaceContextCache = null;
  var surfaceContextKey = "";
  var surfaceContextDirty = true;
  var surfaceContextObserver = null;

  function watchSurfaceContext() {
    if (surfaceContextObserver || !document.documentElement) return;
    var counted = "a, button, form, img, li, ol, option, progress, select, table, tbody, td, textarea, th, tr, ul, input, [role]";
    surfaceContextObserver = new MutationObserver(function (mutations) {
      if (surfaceContextDirty) return;
      for (var i = 0; i < mutations.length; i++) {
        var mutation = mutations[i];
        var target = mutation.target;
        if (target && target.nodeType === 1 && target.closest && target.closest("[data-ask-ai-panel]")) continue;
        var nodes = Array.from(mutation.addedNodes || []).concat(Array.from(mutation.removedNodes || []));
        for (var j = 0; j < nodes.length; j++) {
          var node = nodes[j];
          if (node && node.nodeType === 1 &&
              ((node.matches && node.matches(counted)) || (node.querySelector && node.querySelector(counted)))) {
            surfaceContextDirty = true;
            return;
          }
        }
      }
    });
    surfaceContextObserver.observe(document.documentElement, { childList: true, subtree: true });
  }

  function surfaceContext(fresh) {
    var panel = document.querySelector("[data-ask-ai-panel]");
    var path = location.pathname || "/";
    var surface = "institute";
    if (panel && panel.classList.contains("telegram-mode")) {
      surface = "telegram";
    } else if (panel && panel.classList.contains("cookie-mode")) {
      surface = "cookie";
    } else if (panel && panel.classList.contains("book-mode")) {
      surface = "book";
    } else if (path.indexOf("mission-control") !== -1) {
      surface = "mission-control";
    } else if (path.indexOf("bhv-telegram") !== -1) {
      surface = "bhv-telegram";
    } else if (path.indexOf("dwb") !== -1) {
      surface = "dwb";
    } else if (path.indexOf("career") !== -1) {
      surface = "career";
    } else if (path.indexOf("lvt") !== -1) {
      surface = "lvt";
    }

    var panelOpen = !!(panel && panel.getAttribute("aria-hidden") === "false");
    var museLoaded = !!document.querySelector("#muse-internal");
    var cacheKey = [surface, path, document.title || "", panelOpen ? "open" : "closed", museLoaded ? "loaded" : "none"].join("|");
    watchSurfaceContext();
    if (!fresh && !surfaceContextDirty && surfaceContextCache && surfaceContextKey === cacheKey) {
      return surfaceContextCache;
    }

    var htmlRoles = { a: "link", button: "button", form: "form", img: "picture", li: "listitem", ol: "list", option: "listitem", progress: "progressbar", select: "combobox", table: "table", tbody: "container", td: "cell", textarea: "text", th: "column", tr: "row", ul: "list" };
    var inputRoles = { button: "button", checkbox: "checkbox", date: "datetime", "datetime-local": "datetime", image: "picture", month: "datetime", number: "numberpicker", radio: "radiobutton", range: "slider", submit: "button", text: "text", time: "datetime", week: "datetime" };
    var ariaRoles = { button: "button", link: "link", checkbox: "checkbox", radio: "radiobutton", combobox: "combobox", listbox: "combobox", menu: "contextmenu", menubar: "menubar", menuitem: "menuitem", tab: "tabpage", tablist: "tabpagelist", tree: "tree", treeitem: "treeiem", grid: "table", row: "row", cell: "cell", columnheader: "column", slider: "slider", progressbar: "progressbar", tooltip: "tooltip", toolbar: "toolbar", separator: "separator", scrollbar: "scrollbar", img: "picture", textbox: "text", spinbutton: "numberpicker", switch: "checkbox", dialog: "form", status: "statusbar", list: "list", listitem: "listitem" };
    var counts = {};
    ["button", "cell", "checkbox", "column", "combobox", "container", "contextmenu", "datetime", "desktop", "form", "grip", "host", "indicator", "link", "list", "listitem", "menubar", "menuitem", "numberpicker", "picture", "progressbar", "radiobutton", "row", "scrollbar", "separator", "slider", "statusbar", "table", "tabpage", "tabpagelist", "text", "tittlebar", "toolbar", "tooltip", "tree", "treeiem", "element"].forEach(function (role) { counts[role] = 0; });
    var all = document.querySelectorAll("*");
    for (var i = 0; i < all.length; i++) {
      var el = all[i];
      var tag = (el.tagName || "").toLowerCase();
      var role = null;
      var explicit = el.getAttribute && el.getAttribute("role");
      if (explicit && ariaRoles[explicit]) {
        role = ariaRoles[explicit];
      } else if (tag === "input") {
        role = inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
      } else if (htmlRoles[tag]) {
        role = htmlRoles[tag];
      }
      if (role && counts[role] !== undefined) {
        counts[role] += 1;
      }
    }
    var types = Object.keys(counts).filter(function (key) { return counts[key] > 0; }).length;
    var total = Object.keys(counts).reduce(function (sum, key) { return sum + counts[key]; }, 0);

    surfaceContextCache = {
      surface: surface,
      path: path,
      title: document.title || "",
      panelOpen: panelOpen,
      museLoaded: museLoaded,
      elementTypes: types,
      elements: total,
      counts: counts
    };
    surfaceContextKey = cacheKey;
    surfaceContextDirty = false;
    return surfaceContextCache;
  }

  function renderSpyReport() {
    var ctx = surfaceContext(true);
    var rows = Object.keys(ctx.counts).filter(function (role) {
      return ctx.counts[role] > 0;
    }).sort(function (a, b) {
      return ctx.counts[b] - ctx.counts[a];
    }).map(function (role) {
      return role + ": " + ctx.counts[role];
    }).join("\n");

    var actionable = ctx.counts.button + ctx.counts.link + ctx.counts.text + ctx.counts.combobox + ctx.counts.checkbox + ctx.counts.radiobutton + ctx.counts.menuitem + ctx.counts.tabpage;
    var inputs = ctx.counts.text + ctx.counts.combobox + ctx.counts.checkbox + ctx.counts.radiobutton + ctx.counts.numberpicker;
    var check = actionable > 0
      ? "Check: collection has actionable elements, ready to analyze."
      : "Check: no actionable elements collected, do not analyze yet.";

    return (
      "Spy report. Surface: " + ctx.surface + " (" + ctx.path + ").\n" +
      "Title: " + ctx.title + "\n" +
      "Elements: " + ctx.elements + " in " + ctx.elementTypes + " types.\n" +
      rows + "\n" +
      "Processed: " + actionable + " actionable, " + inputs + " inputs, panel " + (ctx.panelOpen ? "open" : "closed") + ", internal surface " + (ctx.museLoaded ? "loaded" : "not loaded") + ".\n" +
      check
    );
  }

  function modeOf(text) {
    var found = MODE_LABELS[String(text || "").trim().toLowerCase()];
    if (found) activeMode = found;
    return activeMode || undefined;
  }


  var DOWNLOADS_SURFACE_EVENT = {
    objective: "Downloads cycle: create text document, rename 3 times",
    known: "Downloads folder on this machine",
    toDiscover: "Whether create and the 3 renames complete",
    marker: "[CONTINUE]",
    maxCycles: 6,
    surface: [
      { action: "open_folder", folder: "Downloads" },
      { action: "create_text_document", name: "New Text Document.txt" },
      { action: "rename", from: "current", to: "event-1.txt" },
      { action: "rename", from: "current", to: "event-2.txt" },
      { action: "rename", from: "current", to: "event-final.txt" },
      { action: "close_window" }
    ]
  };

  var RESUME_SURFACE_EVENT = {
    objective: "Swap resume: select PDFs, drag-and-drop on the external page, save and verify each ring",
    known: "Signed-in profile, generated full and lean resume PDFs, internal file explorer",
    toDiscover: "Whether each drop lands, saves and verifies in the modal",
    marker: "[CONTINUE]",
    maxCycles: 4,
    surface: [
      { action: "select_resume", variant: "full" },
      { action: "drop_resume", variant: "full" },
      { action: "select_resume", variant: "lean" },
      { action: "drop_resume", variant: "lean" }
    ]
  };

  var JOB_SEARCH_SURFACE_EVENT = {
    objective: "Job search: configure filters, search, collect and apply to verified Easy Apply jobs",
    known: "Signed-in profile, resume profile Elixir/Phoenix, Rust, surface automation, security, detection, SIEM, technical leadership, remote preferred, saved resume attached",
    toDiscover: "Which matching jobs are open and which Easy Apply applications send with confirmation",
    marker: "[CONTINUE]",
    maxCycles: 4,
    surface: [
      { action: "configure_job_filters" },
      { action: "search_jobs" },
      { action: "collect_jobs" },
      { action: "apply_jobs" }
    ]
  };

  function seedSurfaceEvent(saved) {
    try {
      [DOWNLOADS_SURFACE_EVENT, RESUME_SURFACE_EVENT, JOB_SEARCH_SURFACE_EVENT].forEach(function (seed) {
        var key = "mission-events-seeded-" + seed.objective;
        if (localStorage.getItem(key)) return;
        localStorage.setItem(key, "1");
        var exists = saved.some(function (item) {
          return item.objective === seed.objective;
        });
        if (!exists) saved = saved.concat([seed]);
      });
      localStorage.setItem("mission-events", JSON.stringify(saved.slice(0, 20)));
    } catch (e) {}
    return saved;
  }

  function declaredPlanning(value) {
    return value || "not declared";
  }

  function planningText(known, toDiscover) {
    return "Known: " + declaredPlanning(known) + ". To discover: " + declaredPlanning(toDiscover);
  }


  function skeletonAction(payload) {
    try {
      fetch("/api/v1/skeleton/actions", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify(payload)
      }).catch(function () {});
    } catch (e) {}
  }

  function syncHookDefinitions() {
    try {
      fetch("/api/v1/skeleton")
        .then(function (response) { return response.json(); })
        .then(function (data) {
          if (!data || !Array.isArray(data.hooks)) return;
          var saved = savedMissionEvents();
          var known = {};
          saved.forEach(function (item) { known[item.objective] = true; });
          data.hooks.forEach(function (item) {
            if (item && item.objective && !known[item.objective]) saved.push(item);
          });
          try {
            localStorage.setItem("mission-events", JSON.stringify(saved.slice(0, 20)));
          } catch (e) {}
          if (data.hook_state && data.hook_state.objective) {
            try {
              localStorage.setItem("mission-event-live", JSON.stringify(data.hook_state));
            } catch (e) {}
          }
        })
        .catch(function () {});
    } catch (e) {}
  }

  function savedMissionEvents() {
    try {
      var parsed = JSON.parse(localStorage.getItem("mission-events") || "[]");
      return seedSurfaceEvent(Array.isArray(parsed) ? parsed : []);
    } catch (e) {
      return [];
    }
  }

  function saveMissionEvent() {
    if (!missionEvent) {
      return;
    }

    var saved = savedMissionEvents().filter(function (item) {
      return item.objective !== missionEvent.objective;
    });
    var entry = {
      objective: missionEvent.objective,
      known: missionEvent.known || "",
      toDiscover: missionEvent.toDiscover || "",
      marker: missionEvent.marker,
      maxCycles: missionEvent.maxCycles
    };
    if (missionEvent.surface) entry.surface = missionEvent.surface;
    if (missionEvent.name) entry.name = missionEvent.name;
    if (missionEvent.family) entry.family = missionEvent.family;
    saved.unshift(entry);
    try {
      localStorage.setItem("mission-events", JSON.stringify(saved.slice(0, 20)));
    } catch (e) {}
    skeletonAction({ action: "save_hook", event: entry });
  }

  function renderSavedMissionEvents() {
    if (!missionSavedTab || missionEvent) {
      return "";
    }

    var saved = savedMissionEvents();
    if (!saved.length) {
      return "";
    }

    var rows = saved.map(function (item, index) {
      return (
        '<div class="flex items-center gap-2 py-1" data-mission-saved="' + index + '">' +
        '<span class="flex-1 truncate">' + escapeHtml(item.objective) +
        " · Known: " + escapeHtml(declaredPlanning(item.known)) +
        " · To discover: " + escapeHtml(declaredPlanning(item.toDiscover)) + "</span>" +
        '<button type="button" data-mission-run="' + index + '" class="border rounded px-2 py-0.5">Run</button>' +
        '<button type="button" data-mission-edit="' + index + '" class="border rounded px-2 py-0.5">Edit</button>' +
        '<button type="button" data-mission-delete="' + index + '" class="border rounded px-2 py-0.5">Delete</button>' +
        "</div>"
      );
    }).join("");

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed" data-mission-saved-list="true">' +
      '<div class="pt-2"><div class="font-semibold">Saved events</div>' + rows + "</div></div>"
    );
  }

  function renderMissionSetup() {
    if (activeMode !== "mission" || missionEvent) {
      return "";
    }

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed" data-mission-setup="true">' +
      '<div class="pt-2 space-y-2">' +
      '<div class="font-semibold">Event setup</div>' +
      '<label class="block">Objective <input data-mission-objective type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">Known <input data-mission-known type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">To discover <input data-mission-to-discover type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">Marker <input data-mission-marker type="text" class="w-full border rounded px-2 py-1" /></label>' +
      '<label class="block">Max cycles <input data-mission-max-cycles type="number" class="w-full border rounded px-2 py-1" /></label>' +
      '<div class="flex gap-2">' +
      '<button type="button" data-mission-arm class="border rounded px-3 py-1">Arm and send</button>' +
      '<button type="button" data-mission-stop class="border rounded px-3 py-1">Stop</button>' +
      "</div></div></div>"
    );
  }

  function renderMissionStatus() {
    if (!missionEvent) {
      return "";
    }

    return (
      '<div class="max-w-[95%] text-sm leading-relaxed" data-mission-status="true">' +
      '<div class="pt-2">Event ' + missionEvent.step + " armed. Step " + missionEvent.step + "/" + missionEvent.maxCycles +
      " · " + missionEvent.state + (missionEvent.retries ? " (retry " + missionEvent.retries + "/" + MISSION_MAX_RETRIES + ")" : "") + ". Objective: " + escapeHtml(missionEvent.objective) +
      ". Known: " + escapeHtml(declaredPlanning(missionEvent.known)) +
      ". To discover: " + escapeHtml(declaredPlanning(missionEvent.toDiscover)) + "</div></div>"
    );
  }

  var MISSION_WATCHDOG_MS = 90000;
  var MISSION_MAX_RETRIES = 5;
  var missionWatchdogTimer = null;

  function persistMissionEvent() {
    try {
      if (missionEvent && missionEvent.state === "waiting response") {
        localStorage.setItem("mission-event-live", JSON.stringify(missionEvent));
        skeletonAction({ action: "save_hook_state", state: missionEvent });
      } else {
        localStorage.removeItem("mission-event-live");
        skeletonAction({ action: "save_hook_state", state: null });
      }
    } catch (e) {}
  }

  function restoreMissionEvent() {
    try {
      var raw = localStorage.getItem("mission-event-live");
      if (!raw) return;
      var saved = JSON.parse(raw);
      if (saved && saved.objective && saved.marker && saved.maxCycles > 0 && saved.step <= saved.maxCycles) {
        missionEvent = saved;
        missionEvent.state = "waiting response";
        activeMode = "mission";
        var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
        if (panel) {
          renderMessages(panel);
          sendMissionStep(panel);
        }
      }
    } catch (e) {}
  }

  function disseminateMissionEvent(outcome) {
    if (!missionEvent) {
      return;
    }

    var summary =
      "Event " + outcome + ". Objective: " + missionEvent.objective +
      ". Step " + missionEvent.step + "/" + missionEvent.maxCycles +
      ". " + planningText(missionEvent.known, missionEvent.toDiscover) +
      (missionEvent.draft ? ". Last draft: " + missionEvent.draft : "") +
      ".\nNext question: set a new objective in Event setup.";

    missionEvent = null;
    clearMissionWatchdog();
    persistMissionEvent();
    appendAssistantMessage(summary);
  }

  function clearMissionWatchdog() {
    if (missionWatchdogTimer) {
      clearTimeout(missionWatchdogTimer);
      missionWatchdogTimer = null;
    }
  }

  function armMissionWatchdog() {
    clearMissionWatchdog();
    if (!missionEvent || missionEvent.state !== "waiting response") return;
    missionWatchdogTimer = setTimeout(function () {
      if (!missionEvent || missionEvent.state !== "waiting response") return;
      missionEvent.retries = (missionEvent.retries || 0) + 1;
      if (missionEvent.retries > MISSION_MAX_RETRIES) {
        missionEvent.state = "blocked";
        disseminateMissionEvent("blocked, no response after " + MISSION_MAX_RETRIES + " retries");
        var blockedPanel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
        if (blockedPanel) renderMessages(blockedPanel);
        return;
      }
      missionEvent.state = "recovering";
      persistMissionEvent();
      var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
      if (panel) {
        renderMessages(panel);
        missionEvent.state = "waiting response";
        sendMissionStep(panel);
      }
    }, missionEvent.surface ? 660000 : MISSION_WATCHDOG_MS);
  }

  function armMissionEvent(panel) {
    var objective = panel.querySelector("[data-mission-objective]");
    var known = panel.querySelector("[data-mission-known]");
    var toDiscover = panel.querySelector("[data-mission-to-discover]");
    var marker = panel.querySelector("[data-mission-marker]");
    var maxCycles = panel.querySelector("[data-mission-max-cycles]");
    var objectiveValue = objective ? objective.value.trim() : "";
    var markerValue = marker ? marker.value.trim() : "";
    var maxCyclesValue = maxCycles ? parseInt(maxCycles.value, 10) : NaN;

    if (!objectiveValue || !markerValue || !(maxCyclesValue > 0)) {
      return;
    }

    var resumeObjective = /resume|curriculo|curr\u00edculo/i.test(objectiveValue) &&
      /swap|trocar|drop|upload|anexar/i.test(objectiveValue);
    var jobObjective = /job search|search jobs|apply to|vagas/i.test(objectiveValue) &&
      /easy apply|configure filters|collect/i.test(objectiveValue);
    missionEvent = {
      objective: objectiveValue,
      known: known ? known.value.trim() : "",
      toDiscover: toDiscover ? toDiscover.value.trim() : "",
      marker: markerValue,
      maxCycles: resumeObjective ? RESUME_SURFACE_EVENT.surface.length :
        (jobObjective ? JOB_SEARCH_SURFACE_EVENT.surface.length : maxCyclesValue),
      step: 1,
      state: "waiting response",
      draft: null,
      retries: 0
    };
    if (resumeObjective) missionEvent.surface = RESUME_SURFACE_EVENT.surface;
    if (jobObjective) missionEvent.surface = JOB_SEARCH_SURFACE_EVENT.surface;
    saveMissionEvent();
    missionSavedTab = false;
    renderMessages(panel);
    sendMissionStep(panel);
  }

  function advanceMissionEvent(text) {
    if (missionEvent && missionEvent.surface) {
      return;
    }

    if (missionEvent && missionEvent.state === "waiting response" && String(text || "").indexOf("Mission Mode event. Objective: " + missionEvent.objective) === 0) {
      var selfPanel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
      var selfText = "Pong. Step " + missionEvent.step + "/" + missionEvent.maxCycles + " done.";
      if (missionEvent.step < missionEvent.maxCycles) {
        selfText += "\n[DRAFT] next step\n" + missionEvent.marker;
      }
      if (selfPanel) {
        appendAssistantMessage(selfText);
      }
      return;
    }

    if (!missionEvent || missionEvent.state !== "waiting response") {
      return;
    }

    var content = String(text || "");

    if (content.indexOf("[BLOCK]") !== -1) {
      missionEvent.state = "blocked";
      disseminateMissionEvent("blocked");
      return;
    }

    var draft = content.match(/\[DRAFT\]([\s\S]*?)\[\/DRAFT\]/);
    missionEvent.draft = draft ? draft[1].trim() : null;

    if (content.indexOf(missionEvent.marker) !== -1 && missionEvent.step < missionEvent.maxCycles) {
      missionEvent.step += 1;
      missionEvent.retries = 0;
      missionEvent.state = "waiting response";
      var panel = getChatPanel() || document.querySelector("[data-ask-ai-panel]");
      if (panel) {
        sendMissionStep(panel);
      }
    } else {
      missionEvent.state = "closed";
      disseminateMissionEvent("closed");
    }
  }

  function runMissionSurfaceStep(panel) {
    var step = missionEvent.surface[missionEvent.step - 1];
    if (!step) {
      missionEvent.state = "closed";
      disseminateMissionEvent("closed");
      renderMessages(panel);
      return;
    }
    appendAssistantMessage(
      "Mission step " + missionEvent.step + "/" + missionEvent.maxCycles +
      ": " + step.action + (step.variant ? " (" + step.variant + ")" : "") +
      ". Objective: " + missionEvent.objective + ". " +
      planningText(missionEvent.known, missionEvent.toDiscover) + "."
    );
    persistMissionEvent();
    armMissionWatchdog();
    if (step.action === "open_ask_ai") {
      runMicrotaskArm("open_ask_ai").then(function (report) {
        if (!missionEvent) return;
        if (!report.ok) {
          missionEvent.state = "blocked";
          appendAssistantMessage("[BLOCK] Step " + missionEvent.step + " blocked. " + report.detail);
          disseminateMissionEvent("blocked");
          renderMessages(panel);
          return;
        }
        missionEvent.draft = report.detail + " in " + report.ms + "ms";
        appendAssistantMessage("[DRAFT] " + missionEvent.draft + "\nRing verified.");
        missionEvent.state = "closed";
        disseminateMissionEvent("closed, all rings verified");
        renderMessages(panel);
      });
      return;
    }
    var url = apiUrl.replace("/api/ask-ai", "/api/surface-events/run");
    fetch(url, {
      method: "POST",
      headers: { "content-type": "application/json" },
      body: JSON.stringify({ steps: [step] })
    }).then(function (response) {
      return response.json();
    }).then(function (report) {
      if (!missionEvent) return;
      var detail = (report.steps && report.steps[0] && report.steps[0].detail) ||
        report.final || report.error || "";
      if (!report.ok) {
        missionEvent.state = "blocked";
        appendAssistantMessage("[BLOCK] Step " + missionEvent.step + " blocked. " + detail);
        disseminateMissionEvent("blocked");
        renderMessages(panel);
        return;
      }
      missionEvent.draft = detail;
      appendAssistantMessage(
        "[DRAFT] " + detail + "\n" +
        (missionEvent.step < missionEvent.maxCycles ? missionEvent.marker : "Ring verified.")
      );
      if (missionEvent.step < missionEvent.maxCycles) {
        missionEvent.step += 1;
        missionEvent.retries = 0;
        missionEvent.fetchRetries = 0;
        missionEvent.state = "waiting response";
        renderMessages(panel);
        sendMissionStep(panel);
      } else {
        missionEvent.state = "closed";
        disseminateMissionEvent("closed, all rings verified");
        renderMessages(panel);
      }
    }).catch(function (error) {
      if (!missionEvent) return;
      missionEvent.fetchRetries = (missionEvent.fetchRetries || 0) + 1;
      if (missionEvent.fetchRetries <= 2) {
        appendAssistantMessage(
          "Step " + missionEvent.step + " connection lost (" + error.message +
          "). Recovering: resuming the same step, verified rings are not repeated."
        );
        persistMissionEvent();
        setTimeout(function () {
          if (missionEvent && missionEvent.surface) sendMissionStep(panel);
        }, 60000);
        return;
      }
      missionEvent.state = "blocked";
      appendAssistantMessage("[BLOCK] Step " + missionEvent.step + " blocked. Error: " + error.message);
      disseminateMissionEvent("blocked");
      renderMessages(panel);
    });
  }

  function missionSurfaceOpen() {
    return !!document.querySelector("#muse-internal");
  }

  function sendMissionStepDirect(panel, text) {
    var event = missionEvent;
    var step = event.step;
    var controller = new AbortController();
    var timer = setTimeout(function () { controller.abort(); }, 15000);
    persistMissionEvent();
    fetch(apiUrl, {
      signal: controller.signal,
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        messages: [{ role: "user", content: text }],
        model: "muse",
        mode: "mission",
        context: { path: location.pathname || "/", museLoaded: false }
      })
    }).then(function (response) {
      return response.json().then(function (body) {
        if (!response.ok) {
          throw new Error(body && body.error ? body.error : "Ask AI request failed.");
        }
        return body;
      });
    }).then(function (body) {
      clearTimeout(timer);
      if (missionEvent !== event || event.step !== step || event.state !== "waiting response") {
        return;
      }
      clearMissionWatchdog();
      appendAssistantMessage(cleanAssistantContent(body.content) || "[BLOCK] Direct path returned no answer.");
    }).catch(function (error) {
      clearTimeout(timer);
      if (missionEvent !== event || event.step !== step || event.state !== "waiting response") {
        return;
      }
      clearMissionWatchdog();
      appendAssistantMessage("[BLOCK] Direct path failed: " + (error.message || "connection lost"));
    });
  }

  function sendMissionStep(panel) {
    if (!missionEvent) {
      return;
    }

    if (missionEvent.surface) {
      runMissionSurfaceStep(panel);
      return;
    }

    var text =
      "Mission Mode event. Objective: " + missionEvent.objective +
      ". " + planningText(missionEvent.known, missionEvent.toDiscover) +
      ". Step " + missionEvent.step + "/" + missionEvent.maxCycles +
      (missionEvent.draft ? ". Draft: " + missionEvent.draft : "") +
      ". Answer with [DRAFT] for the next step and end with " + missionEvent.marker +
      " to continue, or [BLOCK] when blocked.";

    window.__askAiLastSent = { v: text, t: Date.now() };
    var input = panel.querySelector('textarea[name="message"]');
    if (input && input.value.trim() === text) {
      Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype, "value").set.call(input, "");
      input.dispatchEvent(new Event("input", { bubbles: true }));
    }

    var telegramPanel = document.querySelector("[data-ask-ai-panel]");
    var telegramMode = !!(telegramPanel && telegramPanel.classList.contains("telegram-mode"));

    if (!telegramMode && (!window.ipc || !missionSurfaceOpen())) {
      sendMissionStepDirect(panel, text);
      return;
    }

    if (window.ipc) {
      window.ipc.postMessage((telegramMode ? "telegram_send\n" : "monitor_send\n") + text);
    }
    persistMissionEvent();
    armMissionWatchdog();
  }

