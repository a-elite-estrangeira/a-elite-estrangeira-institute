defmodule AEliteEstrangeiraWeb.IlluminatiCareerControlLiveTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  alias AEliteEstrangeiraWeb.BrowserOpenerHook

  test "GET /illuminati-career-control renders the site shell placeholder", %{conn: conn} do
    html =
      conn
      |> get(~p"/illuminati-career-control")
      |> html_response(200)

    assert html =~ ~s(data-elite-layout="original")
    assert html =~ "<main"
    assert html =~ ~s(class="w-full px-0")
    assert html =~ ~s(id="linkedin-internal")
    assert html =~ ~s(data-visible="true")
    assert html =~ ~s(phx-hook="BrowserOpener")
    refute html =~ ~s(id="muse-internal")
    refute html =~ ~s(id="telegram-internal")
  end

  test "linkedin IPC framing carries visibility and bounds, never a URL" do
    assert BrowserOpenerHook.linkedin_message(true, {1.2, 2.6, 300, 400}) ==
             "linkedin_internal\ntrue\n1,3,300,400"

    assert BrowserOpenerHook.linkedin_message(false, {0, 0, 0, 0}) ==
             "linkedin_internal\nfalse\n0,0,0,0"

    refute BrowserOpenerHook.linkedin_message(true, {0, 0, 10, 10}) =~ "http"
    refute BrowserOpenerHook.linkedin_message(true, {0, 0, 10, 10}) =~ "linkedin.com"
  end

  test "muse and telegram IPC framing are unchanged" do
    assert BrowserOpenerHook.internal_message("https://muse.ai", true, {1.2, 2.6, 300, 400}) ==
             "muse_internal\nhttps://muse.ai\ntrue\n1,3,300,400"

    assert BrowserOpenerHook.telegram_message(true, {1.2, 2.6, 300, 400}) ==
             "telegram_internal\ntrue\n1,3,300,400"
  end

  test "generated hook syncs all three placeholders and hides linkedin on destroy" do
    js = BrowserOpenerHook.js()

    assert js =~ ~S|"linkedin_internal\n" + visible + "\n" + bounds|
    assert js =~ ~S|"telegram_internal\n" + visible + "\n" + bounds|
    assert js =~ ~S|"muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds|
    assert js =~ ~S|window.ipc.postMessage("linkedin_internal\nfalse\n0,0,0,0")|
    assert BrowserOpenerHook.config()["linkedinInternalId"] == "linkedin-internal"
    assert BrowserOpenerHook.config()["telegramInternalId"] == "telegram-internal"
    assert BrowserOpenerHook.config()["internalId"] == "muse-internal"

    assert js =~
             "for (const boxId of [CONFIG.internalId, CONFIG.telegramInternalId, CONFIG.linkedinInternalId]) {"
  end

  test "overlay none framing clears the region" do
    assert BrowserOpenerHook.overlay_message([]) == "overlay_region\nnone"

    assert BrowserOpenerHook.overlay_message(["1,2,300,400"]) ==
             "overlay_region\n1,2,300,400"
  end

  test "generated hook retries overlay none and show instead of deduping a dropped post" do
    js = BrowserOpenerHook.js()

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
    assert html =~ "<span class=\"strong font-semibold\">To discover:</span> who needs a reply?"
    assert html =~ ~s(data-direction-check="ready to collect")
    refute html =~ "default direction"
  end

  test "direction bar is visible above the placeholder and honest about what is live" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    assert html =~ ~s(id="career-direction")
    assert html =~ ~s(data-direction-bar="career-control")
    assert html =~ ~s(aria-labelledby="career-direction-heading")
    assert html =~ "Career Control direction"

    assert html =~
             "Brave Personal profile import. Session state is checked from visible markers only; no credential is read or exported."

    assert html =~
             "<span class=\"strong font-semibold\">Known:</span> Brave Personal profile data imports into Career Control; the signed-in session opens in the original Personal profile"

    assert html =~
             "<span class=\"strong font-semibold\">To discover:</span> Which roles, people or signals need action today?"

    assert html =~
             "<span class=\"strong font-semibold\">Readiness check:</span> ready to collect, default direction"

    {bar_at, _} = :binary.match(html, ~s(id="career-direction"))
    {placeholder_at, _} = :binary.match(html, ~s(id="linkedin-internal"))
    assert bar_at < placeholder_at
    assert html =~ ~s(phx-hook="BrowserOpener")
  end

  test "session health starts unknown with persistent profile metadata only" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    assert html =~ ~s(id="career-session")
    assert html =~ ~s(data-session-state="unknown")
    assert html =~ ~s(data-session-profile="Personal")
    assert html =~ ~s(data-session-locale="pt-BR")
    assert html =~ "Session unknown"
    assert html =~ "last checked"
    assert html =~ "not checked yet"
    assert html =~ "Import Brave Personal"
    refute html =~ "document.cookie"
  end

  test "browser profile import section is visible with Personal-only scope" do
    html = build_conn() |> get(~p"/illuminati-career-control") |> html_response(200)

    assert html =~ ~s(id="browser-profile-import")
    assert html =~ "Browser profile import"
    assert html =~ "Import Brave Personal"
    assert html =~ "Show embedded Personal surface"
    assert html =~ "Check session"
    assert html =~ "opaque copy inside this machine"
    assert html =~ "original Brave Personal profile"
    refute html =~ "document.cookie"
  end
end
