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

  test "spa beforeunload guard never arms on the local shell hosts" do
    alias AEliteEstrangeiraWeb.ShellRouter

    assert ShellRouter.policy().localShellHosts == ["localhost", "127.0.0.1"]

    js = ShellRouter.js()
    assert js =~ ~s|"localShellHosts":["localhost","127.0.0.1"]|
    assert js =~ "POLICY.localShellHosts.indexOf(window.location.hostname) !== -1"
    assert js =~ "if (localShell || current === POLICY.homeId)"

    assert js =~ ~s|window.removeEventListener("beforeunload", guardUnload)|
    assert js =~ ~s|window.addEventListener("beforeunload", guardUnload)|
  end

  test "dwb monitoring, mission control, career control, bhv telegram and whatsapp leads navigate as top-level full pages" do
    alias AEliteEstrangeiraWeb.ShellRouter

    assert ShellRouter.policy().topLevelFullPages == [
             "/illuminati-dwb-monitoring",
             "/illuminati-mission-control",
             "/illuminati-career-control",
             "/illuminati-bhv-telegram",
             "/illuminati-whatsapp-leads"
           ]

    js = ShellRouter.js()

    assert js =~
             ~s|"topLevelFullPages":["/illuminati-dwb-monitoring","/illuminati-mission-control","/illuminati-career-control","/illuminati-bhv-telegram","/illuminati-whatsapp-leads"]|

    assert js =~
             "if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) { location.assign(route.fullPage); return; }"

    assert js =~ "if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) return null;"

    assert js =~
             "state.routes.forEach(function (route) { if (route.fullPage) ensureFrame(route); });"
  end

  test "top-level pages keep their pathname and mission control header items navigate" do
    alias AEliteEstrangeiraWeb.ShellRouter

    js = ShellRouter.js()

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
  end
end
