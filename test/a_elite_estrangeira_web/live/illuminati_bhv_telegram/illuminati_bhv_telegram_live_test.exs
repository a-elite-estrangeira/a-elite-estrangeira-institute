defmodule AEliteEstrangeiraWeb.IlluminatiBhvTelegramLiveTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  test "GET /illuminati-bhv-telegram renders the site shell placeholder", %{conn: conn} do
    html =
      conn
      |> get(~p"/illuminati-bhv-telegram")
      |> html_response(200)

    assert html =~ ~s(data-layout="original")
    assert html =~ "<main"
    assert html =~ ~s(class="w-full px-0")
    assert html =~ ~s(id="telegram-internal")
    assert html =~ ~s(data-visible="true")
    assert html =~ ~s(phx-hook="BrowserOpener")
    refute html =~ ~s(id="muse-internal")
  end

  test "telegram IPC framing carries visibility and rounded bounds, never a URL" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~S|"telegram_internal\n" + visible + "\n" + bounds|
    assert js =~ ".map((value) => Math.round(value))"
    assert js =~ ~S|window.ipc.postMessage("telegram_internal\nfalse\n0,0,0,0")|
    refute js =~ ~S|"telegram_internal\n" + CONFIG.internalUrl|
  end

  test "muse IPC framing is unchanged" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~s|"internalUrl":"https://muse.ai"|
    assert js =~ ~S|"muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds|
  end

  test "generated hook syncs both placeholders and hides telegram on destroy" do
    js = File.read!("lib/a_elite_estrangeira/shell/scripts/browser_opener.js")

    assert js =~ ~S|"telegram_internal\n" + visible + "\n" + bounds|
    assert js =~ ~S|"muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds|
    assert js =~ ~S|window.ipc.postMessage("telegram_internal\nfalse\n0,0,0,0")|
    assert js =~ ~s|"telegramInternalId":"telegram-internal"|
    assert js =~ ~s|"internalId":"muse-internal"|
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
    assert js =~ "CONFIG.syncSoonMs * 2"

    assert js =~ "surfaces.sort((a, b) => Number(b.visible) - Number(a.visible))"
    assert js =~ "delayedSurfaceTimers[surface.boxId] = window.setTimeout("
    assert js =~ "sendInternal(fresh.payload, fresh.boxId, true)"

    assert js =~ "for (const timer of Object.values(delayedSurfaceTimers))"
    assert js =~ "if (mountRetryTimer) window.clearTimeout(mountRetryTimer)"
    assert js =~ ~S|window.ipc.postMessage("overlay_region\nnone")|
    assert js =~ ~S|window.ipc.postMessage("telegram_internal\nfalse\n0,0,0,0")|
  end

  test "telegram placeholder CSS mirrors the muse placeholder height" do
    css =
      "assets/css/*.css"
      |> Path.wildcard()
      |> Enum.map_join("\n", &File.read!/1)

    assert css =~ "#muse-internal{height:calc(100vh - 105px)!important;min-height:0!important}"

    assert css =~
             "#telegram-internal{height:calc(100vh - 105px)!important;min-height:0!important}"

    assert css =~ "body:has(#telegram-internal) footer{display:none!important}"
  end

  test "direction is declared and checked before collection" do
    html = build_conn() |> get(~p"/illuminati-bhv-telegram") |> html_response(200)

    assert html =~ ~s(data-direction-known="Telegram surface opens inside BhV")

    assert html =~
             ~s(data-direction-to-discover="Which conversations need a reply or follow-up today?")

    assert html =~ ~s(data-direction-check="ready to collect, default direction")
  end

  test "declared objective is processed into the direction" do
    html =
      build_conn()
      |> get(
        "/illuminati-bhv-telegram?objective=" <> URI.encode_www_form("  who   needs a reply? ")
      )
      |> html_response(200)

    assert html =~ ~s(data-direction-to-discover="who needs a reply?")
    assert html =~ ~s(data-direction-check="ready to collect")
    refute html =~ "default direction"
  end

  test "direction lives in the backend, no information bar on screen" do
    html = build_conn() |> get(~p"/illuminati-bhv-telegram") |> html_response(200)

    refute html =~ ~s(id="bhv-direction")
    refute html =~ ~s(data-direction-bar="bhv-telegram")
    refute html =~ "BhV Telegram direction"
    assert html =~ ~s(id="telegram-internal")
    assert html =~ ~s(phx-hook="BrowserOpener")

    body = build_conn() |> get("/api/v1/bhv-telegram") |> json_response(200)
    assert body["direction"]["known"] == "Telegram surface opens inside BhV"
    assert body["direction"]["check"] == "ready to collect, default direction"
    assert body["surface"] == "embedded"

    body =
      build_conn()
      |> post("/api/v1/bhv-telegram/actions", %{
        "action" => "set_direction",
        "objective" => "who needs a reply?"
      })
      |> json_response(200)

    assert body["overview"]["direction"]["to_discover"] == "who needs a reply?"
  end
end
