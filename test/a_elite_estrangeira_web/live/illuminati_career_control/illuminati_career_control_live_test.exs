defmodule AEliteEstrangeiraWeb.IlluminatiCareerControlLiveTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  test "GET /illuminati-career-control renders the site shell placeholder", %{conn: conn} do
    html =
      conn
      |> get(~p"/illuminati-career-control")
      |> html_response(200)

    assert html =~ ~s(data-layout="original")
    assert html =~ "<main"
    assert html =~ ~s(class="w-full px-0")
    assert html =~ ~s(id="linkedin-internal")
    assert html =~ ~s(data-visible="true")
    assert html =~ ~s(phx-hook="BrowserOpener")
    refute html =~ ~s(id="muse-internal")
    refute html =~ ~s(id="telegram-internal")
  end

  test "linkedin IPC framing carries visibility and rounded bounds, never a URL" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~S|"linkedin_internal\n" + visible + "\n" + bounds|
    assert js =~ ".map((value) => Math.round(value))"
    assert js =~ ~S|window.ipc.postMessage("linkedin_internal\nfalse\n0,0,0,0")|
    refute js =~ ~S|"linkedin_internal\n" + CONFIG.internalUrl|
    refute js =~ "linkedin.com"
  end

  test "muse and telegram IPC framing are unchanged" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|"internalUrl":"https://muse.ai"|
    assert js =~ ~S|"muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds|
    assert js =~ ~S|"telegram_internal\n" + visible + "\n" + bounds|
  end

  test "generated hook syncs all three placeholders and hides linkedin on destroy" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~S|"linkedin_internal\n" + visible + "\n" + bounds|
    assert js =~ ~S|"telegram_internal\n" + visible + "\n" + bounds|
    assert js =~ ~S|"muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds|
    assert js =~ ~S|window.ipc.postMessage("linkedin_internal\nfalse\n0,0,0,0")|
    assert js =~ ~s|"linkedinInternalId":"linkedin-internal"|
    assert js =~ ~s|"telegramInternalId":"telegram-internal"|
    assert js =~ ~s|"internalId":"muse-internal"|

    assert js =~
             "for (const boxId of [CONFIG.internalId, CONFIG.telegramInternalId, CONFIG.linkedinInternalId]) {"
  end

  test "overlay none framing clears the region" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~S|"overlay_region\n" + (rects.length ? rects.join("\n") : "none")|
    assert js =~ ~S|window.ipc.postMessage("overlay_region\nnone")|
  end

  test "generated hook retries overlay none and show instead of deduping a dropped post" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ "const syncOverlayRegion = (force) => {"
    assert js =~ "if (!force && payload === lastOverlayPayload) return"
    assert js =~ "lastOverlayPayload = null"
    assert js =~ "const sendInternal = (payload, key, force) => {"
    assert js =~ "delete lastPayloads[key]"

    assert js =~ "requestAnimationFrame(() => syncInternal(true))"
    assert js =~ "mountRetryTimer = window.setTimeout(() => {"
    assert js =~ "syncInternal(true)"

    assert js =~ "surfaces.sort((a, b) => Number(b.visible) - Number(a.visible))"
    assert js =~ "const delayedSurfaceTimers = {}"
    assert js =~ "delayedSurfaceTimers[surface.boxId] = window.setTimeout("
    assert js =~ "CONFIG.syncSoonMs * delaySteps"
    assert js =~ "sendInternal(fresh.payload, fresh.boxId, true)"

    assert js =~ "for (const timer of Object.values(delayedSurfaceTimers))"
    assert js =~ "window.clearTimeout(timer)"
    assert js =~ "if (mountRetryTimer) window.clearTimeout(mountRetryTimer)"
    assert js =~ ~S|window.ipc.postMessage("overlay_region\nnone")|
    assert js =~ ~S|window.ipc.postMessage("linkedin_internal\nfalse\n0,0,0,0")|
    assert js =~ ~S|window.ipc.postMessage("telegram_internal\nfalse\n0,0,0,0")|
  end

  test "linkedin placeholder CSS mirrors the muse placeholder height" do
    css =
      "assets/css/*.css"
      |> Path.wildcard()
      |> Enum.map_join("\n", &File.read!/1)

    assert css =~ "#muse-internal{height:calc(100vh - 105px)!important;min-height:0!important}"

    assert css =~
             "#telegram-internal{height:calc(100vh - 105px)!important;min-height:0!important}"

    assert css =~
             "#linkedin-internal{height:calc(100vh - 105px)!important;min-height:0!important}"

    refute css =~ "#linkedin-internal{height:calc(100vh - 500px)"

    assert css =~ "body:has(#linkedin-internal) footer{display:none!important}"
  end

  test "direction is declared and checked before collection" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    assert html =~
             ~s(data-direction-known="Brave Personal profile data imports into Career Control; the signed-in session opens in the original Personal profile")

    assert html =~
             ~s(data-direction-to-discover="Which roles, people or signals need action today?")

    assert html =~ ~s(data-direction-check="ready to collect, default direction")
  end

  test "declared objective is processed into the direction" do
    html =
      build_conn()
      |> get(
        "/illuminati-career-control?objective=" <> URI.encode_www_form("  who   needs a reply? ")
      )
      |> html_response(200)

    assert html =~ ~s(data-direction-to-discover="who needs a reply?")
    assert html =~ ~s(data-direction-to-discover="who needs a reply?")
    assert html =~ ~s(data-direction-check="ready to collect")
    refute html =~ "default direction"
  end

  test "direction lives in the backend, no information bar on screen" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    refute html =~ ~s(id="career-direction")
    refute html =~ "Career Control direction"
    refute html =~ ">Known:<"
    refute html =~ ">Readiness check:<"
    refute html =~ ~s(data-direction-bar="career-control")
    assert html =~ ~s(id="linkedin-internal")
    assert html =~ ~s|style="height:calc(100vh - 105px);min-height:0"|
    assert html =~ ~s(phx-hook="BrowserOpener")
  end

  test "session health is backend state, not screen content" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    refute html =~ ~s(id="career-session")
    refute html =~ "Session unknown"
    refute html =~ "Import Brave Personal"
    refute html =~ "document.cookie"
  end

  test "no old surface section or import controls on screen" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    refute html =~ ~s(id="browser-profile-import")
    refute html =~ "Browser profile import"
    refute html =~ "Show embedded Personal surface"
    refute html =~ "Check session"
    refute html =~ "document.cookie"
  end

  test "career control backend API serves direction, session and actions" do
    conn = build_conn() |> get("/api/v1/career-control")
    body = json_response(conn, 200)

    assert body["direction"]["known"] =~ "Brave Personal"
    assert body["direction"]["to_discover"] == "Which roles, people or signals need action today?"
    assert body["session"]["profile"] == "Personal"
    assert body["session"]["state"] in ["active", "expired", "unknown"]

    assert body["actions"] == [
             "import",
             "check_session",
             "remove_import",
             "generate_resumes",
             "swap_resumes",
             "search_jobs",
             "apply_jobs",
             "list_files",
             "select_file",
             "clear_selection"
           ]

    conn = build_conn() |> post("/api/v1/career-control/actions", %{"action" => "remove_import"})
    assert json_response(conn, 422)["state"] == "confirmation_required"

    conn = build_conn() |> post("/api/v1/career-control/actions", %{"action" => "nope"})
    assert json_response(conn, 422)["error"] == "unknown action"
  end
end
