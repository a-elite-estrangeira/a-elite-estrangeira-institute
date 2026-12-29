try{
const CONFIG = {"bookRun":{"book":1,"eventPrompt":"Step {step} [Mission Mode]: book-{book}, páginas {start}–{end} de {totalPages} (event {step}/{totalEvents}, census before this event: {census}).\r\nRead exactly páginas {start}–{end} of book-{book}, line by line, with 4 readers, and do the work with 4 workers. Inventory before changing anything; regression line by line; dedupe; nothing invented and nothing outside the catalog (a provisional type when a real item has no type yet); totals stay cumulative. Keep originals 100% and show any change, including redaction of raw values, before applying it when approval is required. No course or source names, screenshots, secrets or raw values in GitHub or public documents; names, commits and documents in English. Validate, build and test before claiming done; one checkpoint commit and one schedule row for this event only when already authorized, otherwise stop with [APPROVAL_REQUIRED]. Resume this same Step after a block or approval, never restart at Step 1, and stay idempotent: do not redo completed work.\r\nFinish only when this event is complete and validated. End the reply with exactly one marker as the final line and nothing after it: [CONTINUE] when complete, [BLOCK] when blocked, or [APPROVAL_REQUIRED] when approval is needed.\r\n","intakePrompt":"Step 0 [Mission Mode]: book-{book} intake.\r\nUse the attached book-{book}. If the attachment is missing or unreadable, explain what is missing and end with [BLOCK]. Count the total pages exactly; do not guess. Events are 20 pages each, so totalEvents is the ceiling of totalPages / 20. Split the reading across exactly 4 readers: readers is an array of 4 positive integers summing exactly to totalPages. lastBlockPages is totalPages - (totalEvents - 1) * 20. censusBefore is the current census before this book and censusProjected is censusBefore + totalEvents.\r\nReply with one fenced json block (event-intake) with exactly these keys, in exactly this shape, no extra keys and no other JSON: {\"book\":{book},\"totalPages\":0,\"pagesPerEvent\":20,\"totalEvents\":0,\"lastBlockPages\":0,\"censusBefore\":0,\"censusProjected\":0,\"readers\":[0,0,0,0]} with the zeroes replaced by the real counts. Do not start Step 1 in this reply.\r\nEnd the reply with exactly one marker as the final line and nothing after it: [INTAKE_READY] when the intake is complete and valid, [BLOCK] when blocked, or [APPROVAL_REQUIRED] when approval is needed.\r\n","pagesPerEvent":20},"cookieDefaultPath":"/","cookieLimit":100,"internalId":"muse-internal","internalUrl":"https://muse.ai","linkedinInternalId":"linkedin-internal","messages":{"bridgeUnavailable":"Cookies not applied: the desktop bridge is unavailable. Nothing was sent; your text was kept.","expectedArray":"Cookies not applied: expected a non-empty JSON array. Nothing was sent; your text was kept so you can fix it.","invalidEntry":"Cookies not applied: every entry needs a name and a value. Nothing was sent; your text was kept so you can fix it.","invalidJson":"Cookies not applied: invalid JSON. Nothing was sent; your text was kept so you can fix it.","overLimitPrefix":"Cookies not applied: ","overLimitSuffix":" cookies exceeds the 100-cookie limit. Nothing was sent; reduce to 100 or fewer and try again. Your text was kept."},"placeholders":{"cookies":"Paste your cookies","question":"Ask a question..."},"syncSoonMs":200,"telegramInternalId":"telegram-internal","titles":{"bookRun":"Book run","bookRunOn":"Book run (on)","cookies":"Cookies","cookiesOn":"Cookies (on)","telegram":"Telegram","telegramOn":"Telegram (on)"}}
const BrowserOpener = {
  mounted() { if(window.__cookieInit)window.__cookieInit(); if(window.__cookieSend)window.__cookieSend();
    const lastPayloads = {}
    let lastOverlayPayload = null
    let destroyed = false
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
    const overlayRects = () => {
      const anyOverlayOpen =
        document.querySelector(
          '.navigation-menu_content__VYOa5[data-state="open"], [cmdk-dialog], ' +
            '[role="dialog"][data-state="open"], dialog[open], #profile-menu, ' +
            '#avatar-popover-menu, #original-drag-notice[aria-hidden="false"]'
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
        '#original-drag-notice[aria-hidden="false"]'
      )
      if (shown(dragNotice)) push(dragNotice.getBoundingClientRect())
      if (list.length) {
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
    const delayedSurfaceTimers = {}
    const syncInternal = (force) => {
      if (destroyed) return
      const surfaces = [
        surfacePayload(CONFIG.telegramInternalId, (visible, bounds) =>
          "telegram_internal\n" + visible + "\n" + bounds
        ),
        surfacePayload(CONFIG.linkedinInternalId, (visible, bounds) =>
          "linkedin_internal\n" + visible + "\n" + bounds
        ),
        surfacePayload(CONFIG.internalId, (visible, bounds) =>
          "muse_internal\n" + CONFIG.internalUrl + "\n" + visible + "\n" + bounds
        )
      ].filter(Boolean)
      surfaces.sort((a, b) => Number(b.visible) - Number(a.visible))
      const [first, ...rest] = surfaces
      let sent = first ? sendInternal(first.payload, first.boxId, force) : false
      let delaySteps = 0
      for (const surface of rest) {
        if (sent && (force || surface.payload !== lastPayloads[surface.boxId])) {
          delaySteps += 1
          if (delayedSurfaceTimers[surface.boxId])
            window.clearTimeout(delayedSurfaceTimers[surface.boxId])
          delayedSurfaceTimers[surface.boxId] = window.setTimeout(
            () => {
              delete delayedSurfaceTimers[surface.boxId]
              if (destroyed) return
              const fresh = surfacePayload(surface.boxId, surface.buildPayload)
              if (fresh) sendInternal(fresh.payload, fresh.boxId, true)
            },
            CONFIG.syncSoonMs * delaySteps
          )
        } else if (!sent) {
          sent = sendInternal(surface.payload, surface.boxId, force)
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
    let soonTimer = null
    const scheduleSyncSoon = () => {
      scheduleSync()
      if (soonTimer) window.clearTimeout(soonTimer)
      soonTimer = window.setTimeout(() => {
        soonTimer = null
        scheduleSync()
      }, CONFIG.syncSoonMs)
    }
    let mountRetryTimer = null
    requestAnimationFrame(() => syncInternal(true))
    mountRetryTimer = window.setTimeout(() => {
      mountRetryTimer = null
      syncInternal(true)
    }, CONFIG.syncSoonMs * 2)
    if (window.ResizeObserver) {
      this.__internalObserver = new ResizeObserver(scheduleSync)
      for (const boxId of [CONFIG.internalId, CONFIG.telegramInternalId, CONFIG.linkedinInternalId]) {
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
      for (const timer of Object.values(delayedSurfaceTimers))
        window.clearTimeout(timer)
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
    this.handleEvent("open_browser", ({url, tab}) => {
      if (window.ipc) {
        if (tab) window.ipc.postMessage("mission_open_tab\n" + tab + "\n" + url)
        else window.ipc.postMessage(url)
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
    this.handleEvent("close_tab", ({tab}) => {
      if (window.ipc && tab) window.ipc.postMessage("mission_close_tab\n" + tab)
    })
    this.handleEvent("monitor_send", ({text, tab}) => {
      if (window.ipc) {
        if (tab) window.ipc.postMessage("mission_relay\n" + tab + "\n" + text)
        else window.ipc.postMessage("monitor_send\n" + text)
      }
    })
    window.__instituteMonitorHook = this
    window.__instituteMonitorResponse = (text) => {
      if (window.__instituteMonitorHook) {
        window.__instituteMonitorHook.pushEvent("monitor_response", {text: text})
      }
      const panel = document.querySelector("[data-ask-ai-panel].book-mode")
      if (panel && typeof bookHandleText === "function")
        bookHandleText(panel, text)
    }
  }
}

BrowserOpener.destroyed = function() {
  if (this.__internalCleanup) this.__internalCleanup()
  if (window.ipc) window.ipc.postMessage("muse_internal\n" + CONFIG.internalUrl + "\nfalse\n0,0,0,0")
  if (window.ipc) window.ipc.postMessage("telegram_internal\nfalse\n0,0,0,0")
  if (window.ipc) window.ipc.postMessage("linkedin_internal\nfalse\n0,0,0,0")
  if (window.ipc) window.ipc.postMessage("overlay_region\nnone")
}

const cookieBoundButtons = new WeakSet()
const cookieBoundPanels = new WeakSet()
let cookieObserver = null
let cookieScanQueued = false

function cookieTextarea(panel) {
  return panel.querySelector("#ask-ai-question") || panel.querySelector("textarea")
}

function cookieTip(panel) {
  let best = null
  panel.querySelectorAll("p, div, span").forEach((el) => {
    const text = el.textContent.trim()
    if (!/^Tip:/.test(text)) return
    if (!best || text.length < best.textContent.trim().length) best = el
  })
  return best
}

function cookieModeButtons(panel) {
  const modes = panel.querySelector("#ask-ai-modes")
  if (modes) return Array.from(modes.querySelectorAll("button"))
  const header = panel.querySelector("[data-ask-ai-header]")
  return Array.from(panel.querySelectorAll("button")).filter((button) => {
    if (header && header.contains(button)) return false
    if (button.hasAttribute("data-cookie-toggle")) return false
    if (button.hasAttribute("data-book-run-toggle")) return false
    if (button.hasAttribute("data-telegram-toggle")) return false
    if (button.closest('[role="log"]')) return false
    if (button.closest("form")) return false
    const label = button.getAttribute("aria-label") || ""
    return !/^(Submit|Share chat|New Chat|Close chat|Copy chat as markdown|Cookies|Book run|Telegram)$/.test(label)
  })
}

function cookieApplyState(panel) {
  const on = panel.classList.contains("cookie-mode")
  const bookOn = panel.classList.contains("book-mode")
  const telegramOn = panel.classList.contains("telegram-mode")
  cookieModeButtons(panel).forEach((button) => {
    button.style.display = on || bookOn || telegramOn ? "none" : ""
  })
  const tip = cookieTip(panel)
  if (tip) tip.style.display = on || bookOn || telegramOn ? "none" : ""
  const textarea = cookieTextarea(panel)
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
  const bookToggle = panel.querySelector("[data-book-run-toggle]")
  if (bookToggle) {
    bookToggle.setAttribute("aria-pressed", bookOn ? "true" : "false")
    bookToggle.title = bookOn ? CONFIG.titles.bookRunOn : CONFIG.titles.bookRun
    bookToggle.style.background = bookOn ? "rgba(127, 127, 127, 0.28)" : "transparent"
    bookToggle.style.boxShadow = bookOn ? "inset 0 0 0 1px currentColor" : "none"
    bookToggle.style.opacity = bookOn ? "1" : "0.75"
  }
  const telegramToggle = panel.querySelector("[data-telegram-toggle]")
  if (telegramToggle) {
    telegramToggle.setAttribute("aria-pressed", telegramOn ? "true" : "false")
    telegramToggle.title = telegramOn ? CONFIG.titles.telegramOn : CONFIG.titles.telegram
    telegramToggle.style.background = telegramOn ? "rgba(127, 127, 127, 0.28)" : "transparent"
    telegramToggle.style.boxShadow = telegramOn ? "inset 0 0 0 1px currentColor" : "none"
    telegramToggle.style.opacity = telegramOn ? "1" : "0.75"
  }
  return on
}

function bookApplyState(panel) {
  cookieApplyState(panel)
  return panel.classList.contains("book-mode")
}

function cookieEnsureToggle(panel) {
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
  const actions = header.querySelector("[data-ask-ai-actions]")
  const anchor =
    header.querySelector("[data-emergency-stop]") ||
    header.querySelector("[data-close-chat]") ||
    header.querySelector('button[aria-label="Close chat"]')
  if (actions && anchor && actions.contains(anchor)) {
    if (toggle.parentElement !== actions || toggle.nextElementSibling !== anchor) {
      actions.insertBefore(toggle, anchor)
    }
  } else if (!header.contains(toggle)) {
    header.appendChild(toggle)
  }
  const close = header.querySelector("[data-close-chat]")
  if (actions && close && actions.contains(close) && actions.lastElementChild !== close) {
    actions.appendChild(close)
  }
  if (!cookieBoundButtons.has(toggle)) {
    cookieBoundButtons.add(toggle)
    toggle.addEventListener("click", (event) => {
      event.preventDefault()
      event.stopPropagation()
      if (!panel.classList.contains("cookie-mode")) {
        panel.classList.remove("book-mode")
        panel.classList.remove("telegram-mode")
      }
      panel.classList.toggle("cookie-mode")
      cookieApplyState(panel)
      const textarea = cookieTextarea(panel)
      if (textarea) textarea.focus()
    })
  }
  panel.querySelectorAll('span[aria-live="polite"]').forEach((span) => {
    if (/^\d+\/\d+$/.test(span.textContent.trim())) span.remove()
  })
  cookieApplyState(panel)
}

function cookieSetValue(textarea, value) {
  const setter = Object.getOwnPropertyDescriptor(
    HTMLTextAreaElement.prototype,
    "value"
  )?.set
  if (setter) setter.call(textarea, value)
  else textarea.value = value
  textarea.dispatchEvent(new Event("input", {bubbles: true}))
}

function cookieNotice(textarea, raw, message) {
  if (window.__askAiAppendLocal) window.__askAiAppendLocal(message)
  if (textarea) {
    cookieSetValue(textarea, raw)
    textarea.focus()
  }
}

function cookieAttemptSend(panel) {
  if (!panel.classList.contains("cookie-mode")) return
  const textarea = cookieTextarea(panel)
  if (!textarea) return
  const raw = textarea.value
  if (!raw.trim()) return
  let cookies
  try {
    cookies = JSON.parse(raw)
  } catch (_) {
    cookieNotice(
      textarea,
      raw,
      CONFIG.messages.invalidJson
    )
    return
  }
  if (!Array.isArray(cookies) || cookies.length === 0) {
    cookieNotice(
      textarea,
      raw,
      CONFIG.messages.expectedArray
    )
    return
  }
  if (cookies.length > CONFIG.cookieLimit) {
    cookieNotice(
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
    cookieNotice(
      textarea,
      raw,
      CONFIG.messages.invalidEntry
    )
    return
  }
  if (!window.ipc) {
    cookieNotice(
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
  if (window.__askAiAppendLocal) window.__askAiAppendLocal(raw)
  if (textarea.value) cookieSetValue(textarea, "")
}

const bookBoundButtons = new WeakSet()
const BOOK_WATCHDOG_MS = 90000
const BOOK_MAX_RETRIES = 5
let bookWatchdogTimer = null
let bookWatchdogDeferrals = 0
const BOOK_STATE_KEY = "book-run-v1"

function bookDefaultState() {
  return {
    phase: "idle",
    book: CONFIG.bookRun.book,
    totalPages: null,
    totalEvents: null,
    lastBlockPages: null,
    censusBefore: null,
    censusProjected: null,
    nextStep: 1,
    pendingStep: null,
    lastHash: null,
    retries: 0,
  }
}

function bookLoadState() {
  const state = bookDefaultState()
  try {
    const raw = window.localStorage.getItem(BOOK_STATE_KEY) || window.localStorage.getItem("elite-book-run-v1")
    if (!raw) return state
    const saved = JSON.parse(raw)
    if (!saved || typeof saved !== "object") return state
    for (const key of Object.keys(state)) {
      if (saved[key] !== undefined) state[key] = saved[key]
    }
  } catch (_) {}
  return state
}

function bookSaveState(state) {
  try {
    window.localStorage.setItem(BOOK_STATE_KEY, JSON.stringify(state))
  } catch (_) {}
  return state
}

function bookHash(text) {
  let hash = 5381
  for (let i = 0; i < text.length; i++) {
    hash = ((hash << 5) + hash + text.charCodeAt(i)) >>> 0
  }
  return hash.toString(16)
}

function bookRender(template, values) {
  let text = template
  for (const key of Object.keys(values)) {
    text = text.split("{" + key + "}").join(String(values[key]))
  }
  return text.trim()
}

function bookValidateIntake(intake, expectedBook) {
  if (!intake || typeof intake !== "object" || Array.isArray(intake)) return "not_map"
  const keys = Object.keys(intake).sort().join(",")
  const expectedKeys = [
    "book",
    "censusBefore",
    "censusProjected",
    "lastBlockPages",
    "pagesPerEvent",
    "readers",
    "totalEvents",
    "totalPages",
  ]
    .sort()
    .join(",")
  if (keys !== expectedKeys) return "invalid_keys"
  if (intake.book !== expectedBook) return "wrong_book"
  if (!Number.isInteger(intake.totalPages) || intake.totalPages <= 0)
    return "invalid_total_pages"
  if (intake.pagesPerEvent !== CONFIG.bookRun.pagesPerEvent)
    return "invalid_pages_per_event"
  const totalEvents = Math.ceil(intake.totalPages / CONFIG.bookRun.pagesPerEvent)
  if (intake.totalEvents !== totalEvents) return "invalid_total_events"
  if (
    intake.lastBlockPages !==
    intake.totalPages - (totalEvents - 1) * CONFIG.bookRun.pagesPerEvent
  )
    return "invalid_last_block_pages"
  if (
    !Array.isArray(intake.readers) ||
    intake.readers.length !== 4 ||
    intake.readers.some((reader) => !Number.isInteger(reader) || reader <= 0)
  )
    return "invalid_readers"
  if (intake.readers.reduce((sum, reader) => sum + reader, 0) !== intake.totalPages)
    return "readers_sum_mismatch"
  if (
    !Number.isInteger(intake.censusBefore) ||
    intake.censusBefore < 0 ||
    !Number.isInteger(intake.censusProjected)
  )
    return "invalid_census"
  if (intake.censusProjected !== intake.censusBefore + intake.totalEvents)
    return "census_mismatch"
  return null
}

function bookExtractIntake(text) {
  const candidates = []
  const fence = /```(?:json)?\s*([\s\S]*?)```/g
  let match
  while ((match = fence.exec(text)) !== null) candidates.push(match[1])
  const first = text.indexOf("{")
  const last = text.lastIndexOf("}")
  if (first >= 0 && last > first) candidates.push(text.slice(first, last + 1))
  for (const candidate of candidates) {
    try {
      const parsed = JSON.parse(candidate.trim())
      if (
        parsed &&
        typeof parsed === "object" &&
        !Array.isArray(parsed) &&
        "book" in parsed &&
        "totalPages" in parsed &&
        "readers" in parsed
      )
        return parsed
    } catch (_) {}
  }
  return null
}

function bookMarker(text) {
  const lines = String(text || "")
    .split(/\r?\n/)
    .map((line) => line.trim())
    .filter(Boolean)
  if (!lines.length) return null
  const lastLine = lines[lines.length - 1]
  for (const marker of ["INTAKE_READY", "CONTINUE", "BLOCK", "APPROVAL_REQUIRED"]) {
    if (lastLine === "[" + marker + "]" || lastLine.endsWith("[" + marker + "]"))
      return marker
  }
  return null
}

function bookSend(panel, text) {
  const textarea = cookieTextarea(panel)
  if (!textarea) return false
  window.__askAiLastSent = null
  cookieSetValue(textarea, text)
  window.__askAiLastSent = null
  const form = textarea.closest("form") || panel.querySelector("form")
  if (form && form.requestSubmit) {
    form.requestSubmit()
    return true
  }
  if (form) {
    form.dispatchEvent(new Event("submit", {bubbles: true, cancelable: true}))
    return true
  }
  const submit = panel.querySelector('button[aria-label="Submit"]')
  if (submit) {
    submit.click()
    return true
  }
  return false
}

function bookClearWatchdog() {
  if (bookWatchdogTimer) {
    window.clearTimeout(bookWatchdogTimer)
    bookWatchdogTimer = null
  }
  bookWatchdogDeferrals = 0
}

function bookArmWatchdog() {
  if (bookWatchdogTimer) window.clearTimeout(bookWatchdogTimer)
  bookWatchdogTimer = window.setTimeout(() => {
    bookWatchdogTimer = null
    const panel = document.querySelector("[data-ask-ai-panel]")
    if (!panel || !panel.classList.contains("book-mode")) return
    let state = bookLoadState()
    if (state.phase !== "intake" && state.phase !== "running") return
    if (state.pendingStep === null) return
    const before = [state.phase, state.pendingStep, state.lastHash].join("|")
    bookScanPanel(panel)
    state = bookLoadState()
    if ([state.phase, state.pendingStep, state.lastHash].join("|") !== before) return
    if (state.phase !== "intake" && state.phase !== "running") return
    if (state.pendingStep === null) return
    if (
      panel.querySelector('[data-ai-pending="true"], [data-ai-loading="true"]') &&
      bookWatchdogDeferrals < BOOK_MAX_RETRIES
    ) {
      bookWatchdogDeferrals += 1
      bookArmWatchdog()
      return
    }
    bookWatchdogDeferrals = 0
    state.retries = (state.retries || 0) + 1
    if (state.retries > BOOK_MAX_RETRIES) {
      state.phase = "blocked"
      bookSaveState(state)
      bookDisarm(panel)
      return
    }
    bookSaveState(state)
    if (state.pendingStep === 0) bookSendIntake(panel, state)
    else bookSendStep(panel, state, state.pendingStep)
  }, BOOK_WATCHDOG_MS)
}

function bookSendIntake(panel, state) {
  state.phase = "intake"
  state.pendingStep = 0
  state.nextStep = 1
  bookSaveState(state)
  const sent = bookSend(
    panel,
    bookRender(CONFIG.bookRun.intakePrompt, {book: state.book})
  )
  bookWatchdogDeferrals = 0
  bookArmWatchdog()
  return sent
}

function bookSendStep(panel, state, step) {
  const pagesPerEvent = CONFIG.bookRun.pagesPerEvent
  state.phase = "running"
  state.pendingStep = step
  state.nextStep = step
  bookSaveState(state)
  const sent = bookSend(
    panel,
    bookRender(CONFIG.bookRun.eventPrompt, {
      book: state.book,
      step: step,
      totalEvents: state.totalEvents,
      start: (step - 1) * pagesPerEvent + 1,
      end: Math.min(step * pagesPerEvent, state.totalPages),
      totalPages: state.totalPages,
      census: state.censusBefore + step - 1,
    })
  )
  bookWatchdogDeferrals = 0
  bookArmWatchdog()
  return sent
}

function bookDisarm(panel) {
  bookClearWatchdog()
  if (panel && panel.classList) panel.classList.remove("book-mode")
  if (panel) bookApplyState(panel)
}

function bookHandleText(panel, text, alreadyRendered) {
  const target =
    panel && panel.querySelector ? panel : document.querySelector("[data-ask-ai-panel]")
  if (!target || typeof text !== "string") return false
  const state = bookLoadState()
  if (state.phase !== "intake" && state.phase !== "running") return false
  const marker = bookMarker(text)
  if (!marker) return false
  const hash = bookHash(text)
  if (hash === state.lastHash) return false
  const isBlock = marker === "BLOCK" || marker === "APPROVAL_REQUIRED"
  const isIntake = marker === "INTAKE_READY" && state.phase === "intake"
  const isContinue =
    marker === "CONTINUE" && state.phase === "running" && state.pendingStep !== null
  if (!isBlock && !isIntake && !isContinue) return false
  if (!alreadyRendered && window.__askAiAppendAssistant)
    window.__askAiAppendAssistant(text)
  if (marker === "BLOCK" || marker === "APPROVAL_REQUIRED") {
    state.phase = marker === "BLOCK" ? "blocked" : "approval"
    if (state.pendingStep === null)
      state.pendingStep = state.totalEvents ? state.nextStep : 0
    state.lastHash = hash
    state.retries = 0
    bookSaveState(state)
    bookDisarm(target)
    return true
  }
  if (marker === "INTAKE_READY") {
    if (state.phase !== "intake") return false
    const intake = bookExtractIntake(text)
    if (!intake || bookValidateIntake(intake, state.book)) {
      state.phase = "blocked"
      state.pendingStep = 0
      state.lastHash = hash
      state.retries = 0
      bookSaveState(state)
      bookDisarm(target)
      return true
    }
    state.totalPages = intake.totalPages
    state.totalEvents = intake.totalEvents
    state.lastBlockPages = intake.lastBlockPages
    state.censusBefore = intake.censusBefore
    state.censusProjected = intake.censusProjected
    state.lastHash = hash
    state.retries = 0
    bookSaveState(state)
    bookSendStep(target, state, 1)
    return true
  }
  if (state.phase !== "running" || state.pendingStep === null) return false
  const completed = state.pendingStep
  state.lastHash = hash
  state.retries = 0
  if (completed >= state.totalEvents) {
    state.phase = "done"
    state.nextStep = completed
    state.pendingStep = null
    bookSaveState(state)
    bookDisarm(target)
    return true
  }
  state.nextStep = completed + 1
  state.pendingStep = null
  bookSaveState(state)
  bookSendStep(target, state, completed + 1)
  return true
}

function bookScanPanel(panel) {
  if (!panel.classList.contains("book-mode")) return
  if (panel.querySelector('[data-ai-pending="true"], [data-ai-loading="true"]')) return
  const nodes = panel.querySelectorAll("[data-ai-assistant-content]")
  if (!nodes.length) return
  const last = nodes[nodes.length - 1]
  if (last.closest('[data-ai-pending="true"]')) return
  bookHandleText(panel, last.innerText || last.textContent || "", true)
}

function bookArm(panel) {
  panel.classList.remove("cookie-mode")
  panel.classList.remove("telegram-mode")
  panel.classList.add("book-mode")
  bookApplyState(panel)
  let state = bookLoadState()
  if (state.phase === "idle" || state.phase === "done" || state.book !== CONFIG.bookRun.book) {
    state = bookDefaultState()
    bookSaveState(state)
    bookSendIntake(panel, state)
  } else if (state.phase === "blocked" || state.phase === "approval") {
    state.retries = 0
    bookSaveState(state)
    const resumeStep = state.pendingStep
    if (!state.totalEvents || resumeStep === 0 || resumeStep === null) {
      if (state.totalEvents && resumeStep !== 0)
        bookSendStep(panel, state, state.nextStep || 1)
      else bookSendIntake(panel, state)
    } else {
      bookSendStep(panel, state, resumeStep)
    }
  } else if (state.pendingStep === null) {
    if (state.phase === "intake") bookSendIntake(panel, state)
    else bookSendStep(panel, state, state.nextStep || 1)
  } else {
    bookScanPanel(panel)
    const waiting = bookLoadState()
    if (
      (waiting.phase === "intake" || waiting.phase === "running") &&
      waiting.pendingStep !== null
    )
      bookArmWatchdog()
  }
  const textarea = cookieTextarea(panel)
  if (textarea) textarea.focus()
}

function bookEnsureToggle(panel) {
  const header = panel.querySelector("[data-ask-ai-header]")
  if (!header) return
  const bookToggles = panel.querySelectorAll("[data-book-run-toggle]")
  bookToggles.forEach((extra, index) => {
    if (index > 0) extra.remove()
  })
  let bookToggle = bookToggles[0] || null
  if (!bookToggle) {
    bookToggle = document.createElement("button")
    bookToggle.type = "button"
    bookToggle.dataset.bookRunToggle = ""
    bookToggle.title = CONFIG.titles.bookRun
    bookToggle.setAttribute("aria-label", CONFIG.titles.bookRun)
    bookToggle.setAttribute("aria-pressed", "false")
    bookToggle.innerHTML =
      '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5"><path d="M3 2.5h8.5A1.5 1.5 0 0 1 13 4v9.5H4.5A1.5 1.5 0 0 1 3 12z"/><path d="M3 12.5A1.5 1.5 0 0 1 4.5 11H13"/></svg>'
    bookToggle.style.cssText =
      "background:transparent;border:0;border-radius:6px;cursor:pointer;font-size:16px;padding:6px;opacity:0.75;color:inherit"
  }
  const cookieToggle = panel.querySelector("[data-cookie-toggle]")
  const copy = header.querySelector('[data-testid="copy/button"]')
  const anchor = cookieToggle || (copy ? copy.closest("span") || copy : null)
  if (anchor && anchor.parentElement) {
    const next = bookToggle.nextElementSibling
    const placed =
      bookToggle.parentElement === anchor.parentElement &&
      (next === anchor ||
        (next &&
          next.hasAttribute("data-telegram-toggle") &&
          next.nextElementSibling === anchor))
    if (!placed) {
      if (cookieToggle) anchor.parentElement.insertBefore(bookToggle, cookieToggle)
      else anchor.parentElement.insertBefore(bookToggle, anchor)
    }
  } else if (!header.contains(bookToggle)) {
    header.appendChild(bookToggle)
  }
  if (!bookBoundButtons.has(bookToggle)) {
    bookBoundButtons.add(bookToggle)
    bookToggle.addEventListener("click", (event) => {
      event.preventDefault()
      event.stopPropagation()
      if (panel.classList.contains("book-mode")) {
        panel.classList.remove("book-mode")
        bookApplyState(panel)
      } else {
        bookArm(panel)
      }
    })
  }
  bookApplyState(panel)
}

const telegramBoundButtons = new WeakSet()

function telegramEnsureToggle(panel) {
  const header = panel.querySelector("[data-ask-ai-header]")
  if (!header) return
  const telegramToggles = panel.querySelectorAll("[data-telegram-toggle]")
  telegramToggles.forEach((extra, index) => {
    if (index > 0) extra.remove()
  })
  let telegramToggle = telegramToggles[0] || null
  if (!telegramToggle) {
    telegramToggle = document.createElement("button")
    telegramToggle.type = "button"
    telegramToggle.dataset.telegramToggle = ""
    telegramToggle.title = CONFIG.titles.telegram
    telegramToggle.setAttribute("aria-label", CONFIG.titles.telegram)
    telegramToggle.setAttribute("aria-pressed", "false")
    telegramToggle.innerHTML =
      '<svg width="16" height="16" viewBox="0 0 16 16" fill="none" stroke="currentColor" stroke-width="1.5"><path d="M14 2 7 9"/><path d="M14 2 9.5 14 7 9 2 6.5z"/></svg>'
    telegramToggle.style.cssText =
      "background:transparent;border:0;border-radius:6px;cursor:pointer;font-size:16px;padding:6px;opacity:0.75;color:inherit"
  }
  const cookieToggle = panel.querySelector("[data-cookie-toggle]")
  const copy = header.querySelector('[data-testid="copy/button"]')
  const anchor = cookieToggle || (copy ? copy.closest("span") || copy : null)
  if (anchor && anchor.parentElement) {
    if (
      telegramToggle.parentElement !== anchor.parentElement ||
      telegramToggle.nextElementSibling !== anchor
    ) {
      anchor.parentElement.insertBefore(telegramToggle, anchor)
    }
  } else if (!header.contains(telegramToggle)) {
    header.appendChild(telegramToggle)
  }
  if (!telegramBoundButtons.has(telegramToggle)) {
    telegramBoundButtons.add(telegramToggle)
    telegramToggle.addEventListener("click", (event) => {
      event.preventDefault()
      event.stopPropagation()
      if (!panel.classList.contains("telegram-mode")) {
        panel.classList.remove("cookie-mode")
        panel.classList.remove("book-mode")
      }
      panel.classList.toggle("telegram-mode")
      cookieApplyState(panel)
      const textarea = cookieTextarea(panel)
      if (textarea) textarea.focus()
    })
  }
  cookieApplyState(panel)
}

window.__bookRun = {
  state: () => bookLoadState(),
  handleText: (panel, text) => bookHandleText(panel, text),
}

function cookieBindSend(panel) {
  if (cookieBoundPanels.has(panel)) return
  cookieBoundPanels.add(panel)
  panel.addEventListener(
    "keydown",
    (event) => {
      if (
        event.key === "Enter" &&
        !event.shiftKey &&
        panel.classList.contains("cookie-mode")
      ) {
        event.preventDefault()
        event.stopPropagation()
        event.stopImmediatePropagation()
        cookieAttemptSend(panel)
      }
    },
    true
  )
  panel.addEventListener(
    "click",
    (event) => {
      if (!panel.classList.contains("cookie-mode")) return
      const button = event.target.closest ? event.target.closest("button") : null
      if (!button || button.getAttribute("aria-label") !== "Submit") return
      event.preventDefault()
      event.stopPropagation()
      event.stopImmediatePropagation()
      cookieAttemptSend(panel)
    },
    true
  )
  panel.addEventListener(
    "submit",
    (event) => {
      if (!panel.classList.contains("cookie-mode")) return
      event.preventDefault()
      event.stopPropagation()
      event.stopImmediatePropagation()
      cookieAttemptSend(panel)
    },
    true
  )
}

function headerRemoveBookAndTelegram(panel) {
  panel
    .querySelectorAll("[data-book-run-toggle], [data-telegram-toggle]")
    .forEach((toggle) => toggle.remove())
  if (panel.classList.contains("book-mode") || panel.classList.contains("telegram-mode")) {
    panel.classList.remove("book-mode")
    panel.classList.remove("telegram-mode")
    cookieApplyState(panel)
  }
}

function cookieScan() {
  document.querySelectorAll("[data-ask-ai-panel]").forEach((panel) => {
    headerRemoveBookAndTelegram(panel)
    cookieEnsureToggle(panel)
    cookieBindSend(panel)
  })
}

function cookieEnsureObserver() {
  if (cookieObserver) return
  cookieObserver = new MutationObserver(() => {
    if (cookieScanQueued) return
    cookieScanQueued = true
    requestAnimationFrame(() => {
      cookieScanQueued = false
      cookieScan()
    })
  })
  cookieObserver.observe(document.documentElement, {
    childList: true,
    subtree: true,
    characterData: true,
    attributes: true,
    attributeFilter: ["data-ai-pending", "data-ai-loading"],
  })
}

window.__cookieInit = function () {
  cookieEnsureObserver()
  cookieScan()
}

window.__cookieSend = function () {
  cookieEnsureObserver()
  cookieScan()
}

window.__browserOpener = BrowserOpener

const initCookies = () => {
  if (window.__cookieInit) window.__cookieInit()
  if (window.__cookieSend) window.__cookieSend()
}
if (document.readyState === "loading") {
  document.addEventListener("DOMContentLoaded", initCookies, {once: true})
} else {
  initCookies()
}



}catch(e){console.error('BrowserOpenerHook',e)}
;
