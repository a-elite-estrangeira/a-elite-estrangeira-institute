defmodule AEliteEstrangeiraWeb.BrowserOpenerHook do
  @moduledoc """
  LiveView BrowserOpener hook and Ask AI cookie mode, owned by the
  server.

  There is no browser_opener.js source: the served JavaScript is
  generated here and rendered by the root layout as a data URI
  before app.js, which reads the hook from
  window.__eliteBrowserOpener. The same pattern as RouteState.

  The decision and configuration live in this module: the internal
  browser URL, the overlay re-check delay, the cookie limit and
  validation, the IPC message framing and every user-facing cookie
  message. Cookies and IPC never go up to the server: pasted
  cookies travel only through window.ipc to the desktop shell
  (muse_cookies_apply), with no fetch, beacon or LiveView event
  carrying them. What stays in the browser is the minimal physical
  sensor/actuator: DOM geometry, overlay rects, observers and the
  ipc postMessage calls. It makes no decision of its own.
  """

  @cookie_limit 100

  @config %{
    "internalUrl" => "https://muse.ai",
    "internalId" => "muse-internal",
    "telegramInternalId" => "telegram-internal",
    "syncSoonMs" => 200,
    "cookieLimit" => @cookie_limit,
    "cookieDefaultPath" => "/",
    "placeholders" => %{"cookies" => "Paste your cookies", "question" => "Ask a question..."},
    "titles" => %{"cookies" => "Cookies", "cookiesOn" => "Cookies (on)"},
    "messages" => %{
      "invalidJson" =>
        "Cookies not applied: invalid JSON. Nothing was sent; your text was kept so you can fix it.",
      "expectedArray" =>
        "Cookies not applied: expected a non-empty JSON array. Nothing was sent; your text was kept so you can fix it.",
      "overLimitPrefix" => "Cookies not applied: ",
      "overLimitSuffix" =>
        " cookies exceeds the #{@cookie_limit}-cookie limit. Nothing was sent; reduce to #{@cookie_limit} or fewer and try again. Your text was kept.",
      "invalidEntry" =>
        "Cookies not applied: every entry needs a name and a value. Nothing was sent; your text was kept so you can fix it.",
      "bridgeUnavailable" =>
        "Cookies not applied: the desktop bridge is unavailable. Nothing was sent; your text was kept."
    }
  }

  @doc "The configuration the generated script is built from."
  def config, do: @config

  @doc "Maximum cookies accepted in one paste."
  def cookie_limit, do: @cookie_limit

  @doc """
  Validates a pasted cookie list exactly as the generated script
  does before anything is sent over ipc.
  """
  def validate_cookies(cookies) when is_list(cookies) do
    cond do
      cookies == [] ->
        {:error, :empty}

      length(cookies) > @cookie_limit ->
        {:error, :over_limit}

      Enum.any?(cookies, &invalid_cookie?/1) ->
        {:error, :invalid_entry}

      true ->
        :ok
    end
  end

  def validate_cookies(_cookies), do: {:error, :not_array}

  defp invalid_cookie?(cookie) when is_map(cookie) do
    not (is_binary(cookie["name"]) and cookie["name"] != "" and is_binary(cookie["value"]))
  end

  defp invalid_cookie?(_cookie), do: true

  @doc "IPC message framing for applying cookies in the shell."
  def cookies_message(cookies) when is_list(cookies) do
    lines =
      Enum.map(cookies, fn cookie ->
        [
          cookie["name"],
          cookie["value"],
          cookie["domain"],
          cookie["path"] || @config["cookieDefaultPath"],
          if(cookie["secure"], do: 1, else: 0),
          if(cookie["httpOnly"], do: 1, else: 0),
          cookie["sameSite"] || "",
          cookie["expirationDate"] || ""
        ]
        |> Enum.map_join("\t", &to_string/1)
      end)

    "muse_cookies_apply\n" <> Enum.join(lines, "\n")
  end

  @doc "IPC message framing for the internal browser bounds."
  def internal_message(url, visible, {x, y, width, height}) do
    bounds = Enum.map_join([x, y, width, height], ",", &Integer.to_string(round(&1)))
    "muse_internal\n" <> url <> "\n" <> to_string(visible) <> "\n" <> bounds
  end

  @doc """
  IPC message framing for the Telegram placeholder bounds.

  Unlike the internal Muse browser, no URL travels with it: the
  desktop shell owns the Telegram destination and only needs the
  visibility and the placeholder bounds.
  """
  def telegram_message(visible, {x, y, width, height}) do
    bounds = Enum.map_join([x, y, width, height], ",", &Integer.to_string(round(&1)))
    "telegram_internal\n" <> to_string(visible) <> "\n" <> bounds
  end

  @doc "IPC message framing for the overlay region."
  def overlay_message([]), do: "overlay_region\nnone"
  def overlay_message(rects) when is_list(rects), do: "overlay_region\n" <> Enum.join(rects, "\n")

  @template ~S"""
const CONFIG = __ELITE_CONFIG__
const BrowserOpener = {
  mounted() { if(window.__eliteCookieInit)window.__eliteCookieInit(); if(window.__eliteCookieSend)window.__eliteCookieSend();
    // The internal Muse webview is a native child (build_as_child) and
    // always paints above HTML (airspace), so header overlays can never
    // cover it with z-index. It always keeps its full bounds; instead,
    // the visible overlay rects are sent as an overlay region so the
    // native side can cut those areas out of the webview. No off-screen
    // hiding, no visibility toggle and no reload. Identical payloads
    // (bounds and region alike) are not re-sent, except for the forced
    // mount resends below: the native side throttles internal IPC, so
    // a payload posted back-to-back with another surface can be
    // dropped there, and plain de-duplication would then never send
    // it again (the Telegram slot stayed dark on first open).
    const lastPayloads = {}
    let lastOverlayPayload = null
    let destroyed = false
    // Mark as sent only after the post succeeds; a failed post
    // clears the mark so the next sync retries instead of
    // de-duplicating a payload that never left.
    const sendInternal = (payload, key, force) => {
      if (!window.ipc || (!force && payload === lastPayloads[key])) return false
      try {
        window.ipc.postMessage(payload)
      } catch (_error) {
        delete lastPayloads[key]
        return false
      }
      lastPayloads[key] = payload
      return true
    }
    const shown = (el) => {
      if (!el) return false
      const rect = el.getBoundingClientRect()
      if (rect.width <= 0 || rect.height <= 0) return false
      const style = window.getComputedStyle(el)
      return style.display !== "none" && style.visibility !== "hidden" && style.opacity !== "0"
    }
    // Every visible overlay rect, formatted "x,y,w,h" in viewport
    // coordinates, de-duplicated (a cmdk dialog can also match the
    // dialog selector). Order is stable so the payload guard only
    // fires on a real change.
    const overlayRects = () => {
      // Fast path: no overlay open means nothing to measure. The
      // profile/avatar menus and the cmdk dialog only exist in the DOM
      // while open; the rest carry an explicit open state. One state
      // query replaces every rect/computed-style measurement below,
      // and the payload stays the same empty region as before.
      const anyOverlayOpen =
        document.querySelector(
          '.navigation-menu_content__VYOa5[data-state="open"], [cmdk-dialog], ' +
            '[role="dialog"][data-state="open"], dialog[open], #profile-menu, ' +
            '#avatar-popover-menu, #elite-original-drag-notice[aria-hidden="false"]'
        ) || document.documentElement.hasAttribute("data-ask-ai-open")
      if (!anyOverlayOpen) return []
      const list = []
      const seen = new Set()
      const push = (rect) => {
        if (!rect || rect.width <= 0 || rect.height <= 0) return
        const key = [rect.x, rect.y, rect.width, rect.height]
          .map((value) => Math.round(value))
          .join(",")
        if (seen.has(key)) return
        seen.add(key)
        list.push(key)
      }
      const panels = document.querySelectorAll('.navigation-menu_content__VYOa5[data-state="open"]')
      for (const panel of panels) if (shown(panel)) push(panel.getBoundingClientRect())
      const engaged = document.querySelector('[data-header-menu-engaged="true"]') ||
        document.querySelector('button.navigation-menu_trigger__AmZ48[aria-expanded="true"]')
      if (engaged && panels.length) {
        // Panel still fading in: report the deepest open panel rect so
        // the native webview never covers its lower edge.
        let deepest = null
        for (const panel of panels) {
          const rect = panel.getBoundingClientRect()
          if (rect.width > 0 && rect.height > 0 && (!deepest || rect.bottom > deepest.bottom)) deepest = rect
        }
        push(deepest)
      }
      const dialogs = document.querySelectorAll(
        '[cmdk-dialog], [role="dialog"][data-state="open"], dialog[open]'
      )
      for (const dialog of dialogs) if (shown(dialog)) push(dialog.getBoundingClientRect())
      for (const id of ["profile-menu", "avatar-popover-menu"]) {
        const menu = document.getElementById(id)
        if (shown(menu)) push(menu.getBoundingClientRect())
      }
      if (document.documentElement.hasAttribute("data-ask-ai-open")) {
        const panel = document.querySelector("[data-ask-ai-panel]")
        if (shown(panel)) push(panel.getBoundingClientRect())
      }
      const dragNotice = document.querySelector(
        '#elite-original-drag-notice[aria-hidden="false"]'
      )
      if (shown(dragNotice)) push(dragNotice.getBoundingClientRect())
      if (list.length) {
        // Keep header and banner painted while the main webview is
        // clipped to the overlay region; they sit above the internal
        // webview already and must not disappear with the clip.
        const header = document.querySelector('[data-navigation-header]')
        if (header) push(header.getBoundingClientRect())
        const banner = document.querySelector('[data-profile-banner]')
        if (banner) push(banner.getBoundingClientRect())
      }
      return list
    }
    const syncOverlayRegion = (force) => {
      if (!window.ipc) return
      const rects = overlayRects()
      const payload = "overlay_region\n" + (rects.length ? rects.join("\n") : "none")
      if (!force && payload === lastOverlayPayload) return
      try {
        window.ipc.postMessage(payload)
      } catch (_error) {
        lastOverlayPayload = null
        return
      }
      lastOverlayPayload = payload
    }
    // One placeholder geometry for every native internal surface:
    // the box clipped to main, below the banner/header and inside
    // the viewport. Only the IPC framing differs per surface.
    const surfacePayload = (boxId, buildPayload) => {
      const box = document.getElementById(boxId)
      if (!box || !window.ipc) return null
      const main = document.querySelector("main")
      if (!main) return null
      const rect = box.getBoundingClientRect()
      const mainRect = main.getBoundingClientRect()
      const banner = document.querySelector("[data-profile-banner]")
      const header = document.querySelector("[data-navigation-header]")
      const topLimit = banner
        ? banner.getBoundingClientRect().bottom
        : header
          ? header.getBoundingClientRect().bottom
          : 0
      const baseX = Math.max(rect.x, mainRect.x, 0)
      const baseY = Math.max(rect.y, mainRect.y, topLimit, 0)
      const baseRight = Math.min(rect.x + rect.width, mainRect.x + mainRect.width, window.innerWidth)
      const baseBottom = Math.min(rect.y + rect.height, mainRect.y + mainRect.height, window.innerHeight)
      const width = baseRight - baseX
      const height = baseBottom - baseY
      const visible = width > 0 && height > 0
      const bounds = [baseX, baseY, Math.max(width, 0), Math.max(height, 0)]
        .map((value) => Math.round(value))
        .join(",")
      return {boxId, buildPayload, visible, payload: buildPayload(visible, bounds)}
    }
    // The visible surface goes first. When it was actually posted,
    // the other surface is re-sent after syncSoonMs instead of
    // back-to-back: the native IPC throttle would drop the second
    // post in the same frame and de-duplication would keep it
    // dropped. The delayed post recomputes fresh bounds and is
    // forced, so it also retries a first post the shell dropped.
    let delayedSurfaceTimer = null
    const syncInternal = (force) => {
      if (destroyed) return
      const surfaces = [
        surfacePayload(CONFIG.telegramInternalId, (visible, bounds) =>
          "telegram_internal\n" + visible + "\n" + bounds
        ),
        surfacePayload(CONFIG.internalId, (visible, bounds) =>
          "muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds
        )
      ].filter(Boolean)
      surfaces.sort((a, b) => Number(b.visible) - Number(a.visible))
      const [first, second] = surfaces
      const firstSent = first ? sendInternal(first.payload, first.boxId, force) : false
      if (second) {
        if (firstSent && (force || second.payload !== lastPayloads[second.boxId])) {
          if (delayedSurfaceTimer) window.clearTimeout(delayedSurfaceTimer)
          delayedSurfaceTimer = window.setTimeout(() => {
            delayedSurfaceTimer = null
            if (destroyed) return
            const fresh = surfacePayload(second.boxId, second.buildPayload)
            if (fresh) sendInternal(fresh.payload, fresh.boxId, true)
          }, CONFIG.syncSoonMs)
        } else {
          sendInternal(second.payload, second.boxId, force)
        }
      }
      syncOverlayRegion(force)
    }
    let scheduled = false
    const scheduleSync = () => {
      if (scheduled) return
      scheduled = true
      requestAnimationFrame(() => {
        scheduled = false
        syncInternal()
      })
    }
    // The header menu releases engagement after a 160ms grace period and
    // some overlays close on click/Escape after our first frame, so those
    // paths re-check once shortly after; the payload guard keeps it free
    // when nothing changed.
    let soonTimer = null
    const scheduleSyncSoon = () => {
      scheduleSync()
      if (soonTimer) window.clearTimeout(soonTimer)
      soonTimer = window.setTimeout(() => {
        soonTimer = null
        scheduleSync()
      }, CONFIG.syncSoonMs)
    }
    // Force the first sync and repeat it once after the delayed
    // surface lands: a mount payload dropped by the native IPC
    // throttle (or posted before the shell child existed) is
    // re-sent instead of being de-duplicated away.
    let mountRetryTimer = null
    requestAnimationFrame(() => syncInternal(true))
    mountRetryTimer = window.setTimeout(() => {
      mountRetryTimer = null
      syncInternal(true)
    }, CONFIG.syncSoonMs * 2)
    if (window.ResizeObserver) {
      this.__internalObserver = new ResizeObserver(scheduleSync)
      for (const boxId of [CONFIG.internalId, CONFIG.telegramInternalId]) {
        const box = document.getElementById(boxId)
        if (box) this.__internalObserver.observe(box)
      }
    }
    const overlayObserver = new MutationObserver(scheduleSync)
    overlayObserver.observe(document.documentElement, {
      childList: true,
      subtree: true,
      attributes: true,
      attributeFilter: [
        "data-header-menu-engaged",
        "data-state",
        "aria-expanded",
        "data-ask-ai-open",
        "class",
        "aria-hidden"
      ]
    })
    window.addEventListener("resize", scheduleSync)
    window.addEventListener("scroll", scheduleSync, {capture: true, passive: true})
    document.addEventListener("pointerover", scheduleSync, true)
    document.addEventListener("pointerout", scheduleSyncSoon, true)
    document.addEventListener("pointerdown", scheduleSync, true)
    document.addEventListener("click", scheduleSyncSoon, true)
    document.addEventListener("focusin", scheduleSync, true)
    document.addEventListener("keyup", scheduleSyncSoon, true)
    this.__internalCleanup = () => {
      destroyed = true
      if (soonTimer) window.clearTimeout(soonTimer)
      if (delayedSurfaceTimer) window.clearTimeout(delayedSurfaceTimer)
      if (mountRetryTimer) window.clearTimeout(mountRetryTimer)
      overlayObserver.disconnect()
      if (this.__internalObserver) this.__internalObserver.disconnect()
      window.removeEventListener("resize", scheduleSync)
      window.removeEventListener("scroll", scheduleSync, {capture: true})
      document.removeEventListener("pointerover", scheduleSync, true)
      document.removeEventListener("pointerout", scheduleSyncSoon, true)
      document.removeEventListener("pointerdown", scheduleSync, true)
      document.removeEventListener("click", scheduleSyncSoon, true)
      document.removeEventListener("focusin", scheduleSync, true)
      document.removeEventListener("keyup", scheduleSyncSoon, true)
    }
    this.handleEvent("open_browser", ({url}) => {
      if (window.ipc) {
        window.ipc.postMessage(url)
      }
    })
    this.handleEvent("open_muse_internal", ({url, visible}) => {
      const box = document.getElementById("muse-internal")
      if (box) box.scrollIntoView()
      const rect = box ? box.getBoundingClientRect() : {x: 0, y: 0, width: 0, height: 0}
      if (window.ipc) {
        const bounds = [rect.x, rect.y, rect.width, rect.height]
          .map((value) => Math.round(value))
        const payload =
          "muse_internal\n" + url + "\n" + visible + "\n" + bounds.join(",")
        try {
          window.ipc.postMessage(payload)
          lastPayloads[CONFIG.internalId] = payload
        } catch (_error) {
          delete lastPayloads[CONFIG.internalId]
        }
      }
      syncOverlayRegion()
      if (visible) scheduleSync()
    })
    this.handleEvent("monitor_send", ({text}) => {
      if (window.ipc) {
        window.ipc.postMessage("monitor_send\n" + text)
      }
    })
    window.__instituteMonitorHook = this
    window.__instituteMonitorResponse = (text) => {
      if (window.__instituteMonitorHook) {
        window.__instituteMonitorHook.pushEvent("monitor_response", {text: text})
      }
    }
  }
}

BrowserOpener.destroyed = function() {
  if (this.__internalCleanup) this.__internalCleanup()
  if (window.ipc) window.ipc.postMessage("muse_internal\n" + CONFIG.internalUrl + "\nfalse\n0,0,0,0")
  if (window.ipc) window.ipc.postMessage("telegram_internal\nfalse\n0,0,0,0")
  if (window.ipc) window.ipc.postMessage("overlay_region\nnone")
}

// Cookie mode for every Ask AI panel (Mission, Update, home). The toggle
// sits immediately before the copy button in the expanded header. Init and
// send are idempotent: one MutationObserver, WeakSet-guarded listeners, so
// LiveView swapping a panel rebinds the new nodes without duplicating the
// button or its handlers.
const eliteCookieBoundButtons = new WeakSet()
const eliteCookieBoundPanels = new WeakSet()
let eliteCookieObserver = null
let eliteCookieScanQueued = false

function eliteCookieTextarea(panel) {
  return panel.querySelector("#ask-ai-question") || panel.querySelector("textarea")
}

function eliteCookieTip(panel) {
  let best = null
  panel.querySelectorAll("p, div, span").forEach((el) => {
    const text = el.textContent.trim()
    if (!/^Tip:/.test(text)) return
    if (!best || text.length < best.textContent.trim().length) best = el
  })
  return best
}

function eliteCookieModeButtons(panel) {
  const modes = panel.querySelector("#ask-ai-modes")
  if (modes) return Array.from(modes.querySelectorAll("button"))
  // Home has suggestions instead of modes: buttons outside the header,
  // outside the chat log and outside the submit form.
  const header = panel.querySelector("[data-ask-ai-header]")
  return Array.from(panel.querySelectorAll("button")).filter((button) => {
    if (header && header.contains(button)) return false
    if (button.hasAttribute("data-cookie-toggle")) return false
    if (button.closest('[role="log"]')) return false
    if (button.closest("form")) return false
    const label = button.getAttribute("aria-label") || ""
    return !/^(Submit|Clear chat|Close chat|Copy chat as markdown)$/.test(label)
  })
}

function eliteCookieApplyState(panel) {
  const on = panel.classList.contains("elite-cookie-mode")
  eliteCookieModeButtons(panel).forEach((button) => {
    button.style.display = on ? "none" : ""
  })
  const tip = eliteCookieTip(panel)
  if (tip) tip.style.display = on ? "none" : ""
  const textarea = eliteCookieTextarea(panel)
  if (textarea) {
    textarea.removeAttribute("maxlength")
    textarea.placeholder = on ? CONFIG.placeholders.cookies : CONFIG.placeholders.question
  }
  const toggle = panel.querySelector("[data-cookie-toggle]")
  if (toggle) {
    toggle.setAttribute("aria-pressed", on ? "true" : "false")
    toggle.title = on ? CONFIG.titles.cookiesOn : CONFIG.titles.cookies
    toggle.style.background = on ? "rgba(127, 127, 127, 0.28)" : "transparent"
    toggle.style.boxShadow = on ? "inset 0 0 0 1px currentColor" : "none"
    toggle.style.opacity = on ? "1" : "0.75"
  }
  return on
}

function eliteCookieEnsureToggle(panel) {
  const header = panel.querySelector("[data-ask-ai-header]")
  if (!header) return
  let toggle = panel.querySelector("[data-cookie-toggle]")
  if (!toggle) {
    toggle = document.createElement("button")
    toggle.type = "button"
    toggle.dataset.cookieToggle = ""
    toggle.title = CONFIG.titles.cookies
    toggle.setAttribute("aria-label", CONFIG.titles.cookies)
    toggle.setAttribute("aria-pressed", "false")
    toggle.innerHTML =
      '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5"><circle cx="8" cy="8" r="6"/></svg>'
    toggle.style.cssText =
      "background:transparent;border:0;border-radius:6px;cursor:pointer;font-size:16px;padding:6px;opacity:0.75;color:inherit"
  }
  const copy = header.querySelector('[data-testid="copy/button"]')
  const anchor = copy ? copy.closest("span") || copy : null
  if (anchor && anchor.parentElement) {
    if (toggle.parentElement !== anchor.parentElement || toggle.nextElementSibling !== anchor) {
      anchor.parentElement.insertBefore(toggle, anchor)
    }
  } else if (!header.contains(toggle)) {
    header.appendChild(toggle)
  }
  if (!eliteCookieBoundButtons.has(toggle)) {
    eliteCookieBoundButtons.add(toggle)
    toggle.addEventListener("click", (event) => {
      event.preventDefault()
      event.stopPropagation()
      panel.classList.toggle("elite-cookie-mode")
      eliteCookieApplyState(panel)
      const textarea = eliteCookieTextarea(panel)
      if (textarea) textarea.focus()
    })
  }
  // No character counter and no length limit in either state, including
  // panels cloned back in by LiveView from older markup.
  panel.querySelectorAll('span[aria-live="polite"]').forEach((span) => {
    if (/^\d+\/\d+$/.test(span.textContent.trim())) span.remove()
  })
  eliteCookieApplyState(panel)
}

function eliteCookieSetValue(textarea, value) {
  const setter = Object.getOwnPropertyDescriptor(
    HTMLTextAreaElement.prototype,
    "value"
  )?.set
  if (setter) setter.call(textarea, value)
  else textarea.value = value
  textarea.dispatchEvent(new Event("input", {bubbles: true}))
}

function eliteCookieNotice(textarea, raw, message) {
  // Visible in the chat, never exposing the pasted value; the text is
  // restored afterwards so it can be corrected and resent.
  if (window.__askAiAppendLocal) window.__askAiAppendLocal(message)
  if (textarea) {
    eliteCookieSetValue(textarea, raw)
    textarea.focus()
  }
}

function eliteCookieAttemptSend(panel) {
  if (!panel.classList.contains("elite-cookie-mode")) return
  const textarea = eliteCookieTextarea(panel)
  if (!textarea) return
  const raw = textarea.value
  if (!raw.trim()) return
  let cookies
  try {
    cookies = JSON.parse(raw)
  } catch (_) {
    eliteCookieNotice(
      textarea,
      raw,
      CONFIG.messages.invalidJson
    )
    return
  }
  if (!Array.isArray(cookies) || cookies.length === 0) {
    eliteCookieNotice(
      textarea,
      raw,
      CONFIG.messages.expectedArray
    )
    return
  }
  if (cookies.length > CONFIG.cookieLimit) {
    eliteCookieNotice(
      textarea,
      raw,
      CONFIG.messages.overLimitPrefix +
        cookies.length +
        CONFIG.messages.overLimitSuffix
    )
    return
  }
  if (
    cookies.some(
      (cookie) =>
        !cookie ||
        typeof cookie !== "object" ||
        typeof cookie.name !== "string" ||
        !cookie.name ||
        typeof cookie.value !== "string"
    )
  ) {
    eliteCookieNotice(
      textarea,
      raw,
      CONFIG.messages.invalidEntry
    )
    return
  }
  if (!window.ipc) {
    eliteCookieNotice(
      textarea,
      raw,
      CONFIG.messages.bridgeUnavailable
    )
    return
  }
  const lines = cookies.map((cookie) =>
    [
      cookie.name,
      cookie.value,
      cookie.domain,
      cookie.path || CONFIG.cookieDefaultPath,
      cookie.secure ? 1 : 0,
      cookie.httpOnly ? 1 : 0,
      cookie.sameSite || "",
      cookie.expirationDate || "",
    ].join("\t")
  )
  window.ipc.postMessage("muse_cookies_apply\n" + lines.join("\n"))
  // The sent value stays visible in the chat as a local message.
  if (window.__askAiAppendLocal) window.__askAiAppendLocal(raw)
  if (textarea.value) eliteCookieSetValue(textarea, "")
}

function eliteCookieBindSend(panel) {
  if (eliteCookieBoundPanels.has(panel)) return
  eliteCookieBoundPanels.add(panel)
  // Only Enter (without Shift) and the Submit button send in cookie mode;
  // Clear, Copy, Close and the toggle never do.
  panel.addEventListener(
    "keydown",
    (event) => {
      if (
        event.key === "Enter" &&
        !event.shiftKey &&
        panel.classList.contains("elite-cookie-mode")
      ) {
        event.preventDefault()
        event.stopPropagation()
        event.stopImmediatePropagation()
        eliteCookieAttemptSend(panel)
      }
    },
    true
  )
  panel.addEventListener(
    "click",
    (event) => {
      if (!panel.classList.contains("elite-cookie-mode")) return
      const button = event.target.closest ? event.target.closest("button") : null
      if (!button || button.getAttribute("aria-label") !== "Submit") return
      event.preventDefault()
      event.stopPropagation()
      event.stopImmediatePropagation()
      eliteCookieAttemptSend(panel)
    },
    true
  )
  panel.addEventListener(
    "submit",
    (event) => {
      if (!panel.classList.contains("elite-cookie-mode")) return
      event.preventDefault()
      event.stopPropagation()
      event.stopImmediatePropagation()
      eliteCookieAttemptSend(panel)
    },
    true
  )
}

function eliteCookieScan() {
  document.querySelectorAll("[data-ask-ai-panel]").forEach((panel) => {
    eliteCookieEnsureToggle(panel)
    eliteCookieBindSend(panel)
  })
}

function eliteCookieEnsureObserver() {
  if (eliteCookieObserver) return
  eliteCookieObserver = new MutationObserver(() => {
    if (eliteCookieScanQueued) return
    eliteCookieScanQueued = true
    requestAnimationFrame(() => {
      eliteCookieScanQueued = false
      eliteCookieScan()
    })
  })
  eliteCookieObserver.observe(document.documentElement, {
    childList: true,
    subtree: true,
  })
}

window.__eliteCookieInit = function () {
  eliteCookieEnsureObserver()
  eliteCookieScan()
}

window.__eliteCookieSend = function () {
  eliteCookieEnsureObserver()
  eliteCookieScan()
}

window.__eliteBrowserOpener = BrowserOpener

// Cookie mode must exist on every surface with an Ask AI panel, not only
// where the BrowserOpener hook mounts (Mission). Both calls are idempotent.
const initEliteCookies = () => {
  if (window.__eliteCookieInit) window.__eliteCookieInit()
  if (window.__eliteCookieSend) window.__eliteCookieSend()
}
if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", initEliteCookies, {once: true})
} else {
  initEliteCookies()
}


"""

  @js String.replace(@template, "__ELITE_CONFIG__", Jason.encode!(@config))
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  @doc "The generated JavaScript for the BrowserOpener hook."
  def js, do: @js

  @doc "The generated JavaScript as a base64 data URI, ready to serve."
  def data_uri, do: @data_uri
end
