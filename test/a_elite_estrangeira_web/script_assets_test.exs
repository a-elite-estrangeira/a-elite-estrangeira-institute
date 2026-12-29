defmodule AEliteEstrangeiraWeb.ScriptAssetsTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeiraWeb.ScriptAssets

  test "server decides the application bundle path with content version" do
    app = ScriptAssets.app_path()
    assert String.starts_with?(app, "/assets/js/app.js?vsn=")
    vsn = app |> String.split("?vsn=") |> List.last()
    assert String.length(vsn) == 32
    assert vsn =~ ~r/\A[0-9a-f]{32}\z/
  end

  test "only the application bundle intention is resolved by the server" do
    assert ScriptAssets.src("app.js") == ScriptAssets.app_path()

    for removed <-
          ~w(71V03zxoJvkhJ9MHcPhY4uvq.js navigation-hover-original.js drag-notice-original.js audio-sound.js sound-toggle.js sound-loader.js sla-marks.js ../secret.js) do
      assert_raise ArgumentError, fn -> ScriptAssets.src(removed) end
    end
  end

  test "shell beforeunload guard never arms on the local shell hosts" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/shell_router.js")
    assert js =~ ~s|"localShellHosts":["localhost","127.0.0.1"]|
    assert js =~ "POLICY.localShellHosts.indexOf(window.location.hostname) !== -1"
    assert js =~ "if (localShell || current === POLICY.homeId)"

    assert js =~ ~s|window.removeEventListener("beforeunload", guardUnload)|
    assert js =~ ~s|window.addEventListener("beforeunload", guardUnload)|
  end

  test "dwb monitoring, mission control, career control, bhv telegram and whatsapp leads navigate as top-level full pages" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/shell_router.js")

    assert js =~
             ~s|"topLevelFullPages":["/illuminati-dwb-monitoring","/illuminati-mission-control","/illuminati-career-control","/illuminati-bhv-telegram","/illuminati-whatsapp-leads"]|

    assert js =~
             "if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) { location.assign(route.fullPage); return; }"

    assert js =~ "if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) return null;"

    assert js =~
             "state.routes.forEach(function (route) { if (route.fullPage) ensureFrame(route); });"
  end

  test "top-level pages keep their pathname and mission control header items navigate" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/shell_router.js")

    assert js =~ "var bootRoute = null;"
    assert js =~ "if (route.fullPage === window.location.pathname) bootRoute = route;"
    assert js =~ "var current = bootRoute ? bootRoute.id : POLICY.homeId;"
    assert js =~ ~s|history.replaceState(bootState, "", window.location.pathname);|

    refute js =~ "if (document.getElementById(POLICY.internalMarkerId)) return;"
    assert js =~ "if (document.getElementById(POLICY.internalMarkerId)) {"
    assert js =~ "var internalByPath = {};"

    assert js =~
             "if (route.fullPage !== window.location.pathname) location.assign(route.fullPage);"

    assert js =~ "location.assign(POLICY.rootPath);"
  end

  test "hashed standalone script machinery is gone" do
    refute function_exported?(ScriptAssets, :hashed?, 1)
    refute function_exported?(ScriptAssets, :hashed_path, 1)
  end

  test "mission planning is declared as not declared without blocking arm" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/ask_ai_mission.js")

    assert js =~ "return value || \"not declared\";"
    assert js =~ "function planningText(known, toDiscover)"
    assert js =~ "planningText(missionEvent.known, missionEvent.toDiscover)"
    assert js =~ "RESUME_SURFACE_EVENT"
    assert js =~ "select_resume"
    assert js =~ "drop_resume"
    assert js =~ "JOB_SEARCH_SURFACE_EVENT"
    assert js =~ "configure_job_filters"
    assert js =~ "collect_jobs"
    assert js =~ "apply_jobs"
    assert js =~ "runMissionSurfaceStep"
    assert js =~ "escapeHtml(declaredPlanning(item.known))"
    assert js =~ "escapeHtml(declaredPlanning(item.toDiscover))"
    assert js =~ "escapeHtml(declaredPlanning(missionEvent.known))"
    assert js =~ "if (!objectiveValue || !markerValue || !(maxCyclesValue > 0))"
    refute js =~ "!knownValue"
    refute js =~ "!toDiscoverValue"
  end

  test "ask ai formats markdown, keeps past chats selector on top and spy out of the header" do
    js =
      File.read!("lib/a_elite_estrangeira/shell/scripts/ask_ai_markdown.js") <>
        File.read!("lib/a_elite_estrangeira/shell/scripts/ask_ai_panel.js") <>
        File.read!("lib/a_elite_estrangeira/shell/scripts/ask_ai_mission.js") <>
        File.read!("lib/a_elite_estrangeira/shell/scripts/ask_ai.js")

    panel =
      File.read!("lib/a_elite_estrangeira_web/components/site_layout/ask_ai_panel.html.heex")

    assert js =~ "function renderMarkdown(text)"
    assert js =~ "white-space:pre"
    assert js =~ "isTableRow"
    assert js =~ "data-ask-ai-chat-selector"
    assert panel =~ "Past chats"
    assert js =~ "No past chats yet."
    assert js =~ "chatGroupLabel"
    assert panel =~ "data-ask-ai-chat-selector"
    assert panel =~ "data-share-chat"
    refute js =~ "+ New"
    assert js =~ "function switchChat(panel, id)"
    assert js =~ "function newChat(panel)"
    assert js =~ "window.__askAiSpy"
    refute panel =~ "data-spy-surface"
    refute js =~ "data-spy-surface"
    assert panel =~ ~s|data-ask-ai-model="muse"|
    assert panel =~ ~s|data-ask-ai-model="ask-ai"|
    assert panel =~ "AI models"
    assert panel =~ ~s|class="w-[360px] h-full"|
    {chats_at, _} = :binary.match(panel, "data-ask-ai-chats")
    {models_at, _} = :binary.match(panel, "data-ask-ai-models")
    {log_at, _} = :binary.match(panel, ~s|role="log"|)
    assert chats_at < models_at
    assert models_at < log_at
    assert js =~ "function renderModelTabs(panel)"
    assert js =~ "function selectModel(panel, model)"
    assert js =~ "model: activeModel"
    assert js =~ "MICROTASK_CATALOG"
    assert js =~ "open_ask_ai"
    assert js =~ "window.__microtaskCommand"
    assert js =~ "window.__microtaskOffered"
    assert js =~ "microtask-runs"
    assert js =~ "data-microtask-offered"
    assert panel =~ "data-microtask-offer"
    assert js =~ "function microtaskPredict(surface)"
    assert js =~ "microtask-predict-feedback"
    assert js =~ "predicted from measured history"
    assert js =~ "never runs alone"
    assert js =~ "winner.score / total < 0.6"
    assert js =~ "window.__microtaskPredict"
    assert js =~ "window.__microtaskIgnore"
    assert js =~ "data-microtask-warm"
    assert panel =~ "data-microtask-dismiss"
    assert panel =~ "Ignore predicted arm"
    assert js =~ "function microtaskStats()"
    assert js =~ "function microtaskLessons()"
    assert js =~ "function microtaskRank()"
    assert js =~ "demote_until_success"
    assert js =~ "budget_breach_watch"
    assert js =~ "budget_tightened"
    assert js =~ "microtask-lessons"
    assert js =~ "data-microtask-rank"
    assert js =~ "data-microtask-lessons"
    assert js =~ "window.__microtaskStats"
    assert js =~ "window.__microtaskLessons"
    assert panel =~ "data-emergency-stop"
    assert panel =~ "Emergency stop"
    assert js =~ "window.__emergencyStop"
    assert js =~ "window.__emergencyReset"
    assert js =~ "emergency_stop"
    assert js =~ "Reset never restarts the machine"
    assert panel =~ "data-ask-ai-actions"
    assert panel =~ "data-close-chat"
    assert panel =~ ~s|data-emergency-state="idle"|
    assert js =~ "emergencySomethingHappening"
    assert js =~ "IDLE - GREEN STARTS, YELLOW PAUSES A RUN, RED LATCHES STOP"
    assert js =~ "data-heartbeat-continue"
    assert js =~ "data-heartbeat-pause"
    assert js =~ "heartbeat_pause"
    assert js =~ "PAUSED - YELLOW HOLD, GREEN CONTINUES FROM HERE"
    assert js =~ "window.__heartbeatPause"
    assert js =~ "window.__heartbeatContinue"
    assert js =~ "setInterval(refreshEmergencyStop, 5000)"
    assert js =~ "data-emergency-hmi"
    assert js =~ "data-emergency-central"
    assert js =~ "ALARM - EMERGENCY STOP LATCHED"
    assert js =~ "EXTERNAL "
    assert js =~ "INTERNAL "
    assert js =~ "Acknowledge silences the alarm only"
    assert js =~ "window.__emergencyHmi"
    assert js =~ "data-emergency-options"
    assert js =~ "emergencyOptionsHost"
    assert js =~ "max-height:46vh"
    assert js =~ "white-space:normal"
    assert js =~ "EMERGENCY STOP REQUESTED"
    assert js =~ "Opens inside Ask AI; the round button inside latches it stopped"
    assert js =~ "Round red emergency button: warning output is sent and recorded first"
    assert js =~ "emergency_reset_request"
    assert js =~ "SURE? RESET REQUESTED AND RECORDED"
    assert js =~ "window.__emergencyResetRequest"
    assert js =~ "border-radius:50%"
    assert js =~ "RUNNING - GREEN CONTINUING, YELLOW PAUSES, RED LATCHES STOP"
    assert panel =~ "the round button inside latches the machine stopped"
    assert js =~ "var currentPanel = getChatPanel();"
    assert js =~ ~s|querySelector("button[data-emergency-stop]")|
    refute js =~ ~s|querySelector("[data-emergency-stop]")|
    assert panel =~ ~s|data-emergency-options=""|
    refute js =~ "[data-ask-ai-models]\", '[role=\"log\"]'"
    {stop_at, _} = :binary.match(panel, "data-emergency-stop")
    {close_at, _} = :binary.match(panel, "data-close-chat")
    assert stop_at < close_at
    assert js =~ "window.__microtaskRank"
    assert js =~ "effectiveBudgetMs"
    assert js =~ "never predicted warm until a run "
    assert js =~ "function missionSurfaceOpen()"
    assert js =~ "function sendMissionStepDirect(panel, text)"
    assert js =~ "if (!telegramMode && (!window.ipc || !missionSurfaceOpen()))"
    assert js =~ "sendMissionStepDirect(panel, text);"
  end

  test "boot marks own the globals other scripts read and retry only the retry status below the attempt ceiling" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/boot_marks.js")

    assert js =~ ~s|"firstFrameGlobal":"__sla_first_frame"|
    assert js =~ ~s|"firstHeartbeatGlobal":"__sla_first_heartbeat"|
    assert js =~ ~s|"backoffGlobal":"__backoff"|
    assert js =~ ~s|"retryStatus":429|
    assert js =~ ~s|"maxAttempt":5|
    refute js =~ "__SITE_CONFIG__"
    assert js =~ "response.status !== CONFIG.retryStatus || attempt >= CONFIG.maxAttempt"
  end

  test "boot marks backoff doubles from one second, caps at thirty and waits the jittered half-to-full base unless Retry-After is longer" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/boot_marks.js")

    assert js =~ ~s|"baseDelayMs":1000|
    assert js =~ ~s|"maxDelayMs":30000|
    assert js =~ "Math.min(CONFIG.maxDelayMs, CONFIG.baseDelayMs * 2 ** attempt)"
    assert js =~ "Math.max(retryAfter * 1000, base / 2 + Math.random() * (base / 2))"
  end

  test "browser opener book run is book 1 with 20 pages per event and validates the closed intake" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|"bookRun":{"book":1,|
    assert js =~ ~s|"pagesPerEvent":20|
    assert js =~ "function bookValidateIntake(intake, expectedBook)"
    assert js =~ ~s|if (intake.book !== expectedBook) return "wrong_book"|
    assert js =~ "Math.ceil(intake.totalPages / CONFIG.bookRun.pagesPerEvent)"
    assert js =~ ~s|if (intake.totalEvents !== totalEvents) return "invalid_total_events"|
    assert js =~ "intake.readers.reduce((sum, reader) => sum + reader, 0) !== intake.totalPages"
    assert js =~ ~s|return "readers_sum_mismatch"|
    assert js =~ "intake.censusProjected !== intake.censusBefore + intake.totalEvents"
    assert js =~ ~s|return "census_mismatch"|
  end

  test "browser opener intake and event prompts carry their markers and page range" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ "book-{book} intake"
    assert js =~ "event-intake"
    assert js =~ "[INTAKE_READY]"
    assert js =~ "bookRender(CONFIG.bookRun.intakePrompt, {book: state.book})"
    assert js =~ "Step {step}"
    assert js =~ "páginas {start}–{end}"
    assert js =~ "[CONTINUE]"
    assert js =~ "start: (step - 1) * pagesPerEvent + 1"
    assert js =~ "end: Math.min(step * pagesPerEvent, state.totalPages)"
  end

  test "browser opener carries the book run toggle, state key and intake marker before the cookie toggle" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ "data-book-run-toggle"
    assert js =~ "book-run-v1"
    assert js =~ "INTAKE_READY"
    assert js =~ ~r/insertBefore\(\s*bookToggle\s*,\s*cookieToggle\s*\)/
  end

  test "browser opener scopes Ask AI selectors to the panel and dedupes book toggles" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|panel.querySelectorAll("[data-book-run-toggle]")|
    assert js =~ "if (index > 0) extra.remove()"
    assert js =~ ~s|panel.querySelector("#ask-ai-question")|
    refute js =~ ~s|document.querySelector("#ask-ai-question")|
    refute js =~ ~s|document.querySelector("[data-cookie-toggle]")|
    refute js =~ ~s|document.querySelector("[data-book-run-toggle]")|
  end

  test "ask ai common question goes direct without the mission surface and keeps the bridge when it is open" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/agent_md.js")

    assert js =~
             "function bridgeOpen(t){return telegramMode(t)||panelMode(t,'book-mode')||!!document.querySelector('#muse-internal');}"

    assert js =~ "function send(e){if(cookieMode(t)||!bridgeOpen(t))return;"
    assert js =~ "t.addEventListener('input',function(){if(cookieMode(t)||!bridgeOpen(t))return;"

    assert js =~
             "function bridgeOpen(){var p=document.querySelector('[data-ask-ai-panel]');return telegramActive()||!!(p&&p.classList.contains('book-mode'))||!!document.querySelector('#muse-internal');}"

    assert js =~
             ~S{if(body.indexOf('"mode":"')!==-1||!bridgeOpen())return origFetch.apply(this,arguments);}

    assert js =~ "var pendingTimeoutMs=180000;"
  end

  test "telegram send framing is the telegram ipc prefix" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/ask_ai_mission.js")

    assert js =~ ~S|(telegramMode ? "telegram_send\n" : "monitor_send\n") + text|
  end

  test "browser opener decides the telegram toggle titles and inserts it before the cookie toggle" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|"telegram":"Telegram"|
    assert js =~ ~s|"telegramOn":"Telegram (on)"|
    assert js =~ "data-telegram-toggle"
    assert js =~ "telegram-mode"
    assert js =~ ~r/insertBefore\(\s*telegramToggle\s*,\s*anchor\s*\)/
    assert js =~ "telegramEnsureToggle(panel)"
  end

  test "browser opener keeps cookie, book and telegram modes exclusive" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|panel.classList.remove("telegram-mode")|
    assert js =~ ~s|panel.classList.toggle("telegram-mode")|
    assert js =~ ~s|panel.classList.toggle("cookie-mode")|
    assert js =~ ~s|panel.classList.add("book-mode")|
  end

  test "browser opener dedupes telegram toggles and scopes selectors to the panel" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|panel.querySelectorAll("[data-telegram-toggle]")|
    refute js =~ ~s|document.querySelector("[data-telegram-toggle]")|
  end

  test "avatar menu offers Admin, Exterior and Client below Sign in and Sign up" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/site_menus.js")

    sign_in = :binary.match(js, ~s|"profile-menu-login", "Sign in"|) |> elem(0)
    sign_up = :binary.match(js, ~s|"profile-menu-signup", "Sign up"|) |> elem(0)
    admin = :binary.match(js, ~s|"profile-menu-admin", "Admin", "admin"|) |> elem(0)
    exterior = :binary.match(js, ~s|"profile-menu-exterior", "Exterior", "exterior"|) |> elem(0)
    client = :binary.match(js, ~s|"profile-menu-client", "Client", "client"|) |> elem(0)

    assert sign_in < sign_up
    assert sign_up < admin
    assert admin < exterior
    assert exterior < client
    assert js =~ ~s|fetch("/api/v1/admin-roles"|
    assert js =~ ~s|fetch("/auth/session"|
    assert js =~ ~s|fetch("/auth/logout"|
    assert js =~ ~s|data-panel-section="|
    assert js =~ ~s|data-admin-role="|
  end

  test "Admin, Exterior and Client swap the main content instead of opening a loose panel" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/site_menus.js")

    assert js =~ ~s|openPanelPage("admin")|
    assert js =~ ~s|openPanelPage("exterior")|
    assert js =~ ~s|openPanelPage("client")|
    assert js =~ ~s|document.querySelector("main")|
    assert js =~ ~s|data-panel-page="|
    assert js =~ "savedMainNodes"
    assert js =~ "data-panel-page-back"
    refute js =~ "openAdminPanel"
    refute js =~ "openExteriorPanel"
    refute js =~ "openClientPanel"
  end

  test "panel pages own a history entry so back and forward return to the right page" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/site_menus.js")

    assert js =~ "state.panelView = view"
    assert js =~ "history.pushState(panelHistoryState(view)"
    assert js =~ ~s|window.addEventListener("popstate"|
    assert js =~ "openPanelPage(view, { record: false })"
    assert js =~ "history.back()"
    assert js =~ "goBackFromPanel"
    assert js =~ "panelNavSeq"
  end

  test "admin page is fail-closed and other panels render no role data" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/site_menus.js")

    assert js =~ "payload.can_view_admin_panel === true"
    assert js =~ "Not available from outside the installation."
    assert js =~ ~s|view === "admin" ? rolesMarkup(payload) : ""|
  end

  test "account SPA lazy-loads the account controller and declares the shell contract" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/account_spa.js")
    router = File.read!("lib/a_elite_estrangeira/shell/scripts/shell_router.js")
    scripts = File.read!("lib/a_elite_estrangeira/shell/scripts.rs")

    assert js =~ "window.AccountSPA"
    assert js =~ ~s|var HOST_ID = "account-spa-host"|
    assert js =~ ~s|var STATE_KEY = "accountView"|
    assert js =~ ~s|var CLASS = "account-spa-active"|
    assert js =~ ~s|loadScript("/src/js/account.js")|
    assert js =~ "window.Account.mount(page)"
    assert js =~ ~s|document.querySelector("main")|
    assert js =~ "[data-account-mount]"
    assert js =~ ~s|document.addEventListener("DOMContentLoaded", start, { once: true })|
    refute js =~ "Array.from(document.body.children)"
    refute js =~ "Abrindo "
    assert router =~ ~s|"accountGlobal":"AccountSPA"|
    assert scripts =~ ~s|include_str!("scripts/account_spa.js")|
  end

  test "restored account pages use local assets and no dead footer links" do
    for page <- ["priv/static/login.html", "priv/static/signup.html"] do
      html = File.read!(page)
      assert html =~ ~s|href="/src/css/account.css"|
      assert html =~ ~s|src="/src/js/account.js"|
      assert html =~ ~s|href="/yESTcHK.ico"|
      refute html =~ "fonts.googleapis.com"
      refute html =~ "fonts.gstatic.com"
      refute html =~ "/footer/company-"
      refute html =~ "<style>"
      refute html =~ "<footer"
      refute html =~ "data-account-language"
    end

    css = File.read!("priv/static/src/css/account.css")
    refute css =~ "bg-repeat"
    refute css =~ ".footer"
    assert css =~ ".frame{width:min(968px,100%)}"
    refute File.exists?("priv/static/src/images/bg-repeat.png")

    spa = File.read!("lib/a_elite_estrangeira/shell/scripts/account_spa.js")
    assert spa =~ ~s|document.querySelector("footer")|
    assert spa =~ ".page{min-height:0;padding:48px 0}"

    account = File.read!("priv/static/src/js/account.js")
    assert account =~ "window.Account"
    assert account =~ ~s|"X-CSRF-Token"|
    refute account =~ "EliteAccount"
    refute account =~ "X-Elite-CSRF"
  end

  test "ask ai header has no book or telegram toggle and close stays last" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")
    assert js =~ "headerRemoveBookAndTelegram"
    assert js =~ ~s|querySelectorAll("[data-book-run-toggle], [data-telegram-toggle]")|
    refute js =~ "bookEnsureToggle(panel)\n    telegramEnsureToggle(panel)"
    assert js =~ "actions.appendChild(close)"
  end
end
