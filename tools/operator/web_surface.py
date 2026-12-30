from __future__ import annotations

import json
import re
import time


HTML_ROLES = {
    "a": "link", "button": "button", "form": "form", "img": "picture",
    "li": "listitem", "ol": "list", "option": "listitem",
    "progress": "progressbar", "select": "combobox", "table": "table",
    "tbody": "container", "td": "cell", "textarea": "text",
    "th": "column", "tr": "row", "ul": "list",
}
INPUT_ROLES = {
    "button": "button", "checkbox": "checkbox", "date": "datetime",
    "datetime-local": "datetime", "image": "picture", "month": "datetime",
    "number": "numberpicker", "radio": "radiobutton", "range": "slider",
    "submit": "button", "text": "text", "time": "datetime", "week": "datetime",
}
ARIA_ROLES = {
    "button": "button", "link": "link", "checkbox": "checkbox",
    "radio": "radiobutton", "combobox": "combobox", "listbox": "combobox",
    "menu": "contextmenu", "menubar": "menubar", "menuitem": "menuitem",
    "tab": "tabpage", "tablist": "tabpagelist", "tree": "tree",
    "treeitem": "treeiem", "grid": "table", "row": "row", "cell": "cell",
    "columnheader": "column", "slider": "slider",
    "progressbar": "progressbar", "tooltip": "tooltip", "toolbar": "toolbar",
    "separator": "separator", "scrollbar": "scrollbar", "img": "picture",
    "textbox": "text", "spinbutton": "numberpicker", "switch": "checkbox",
    "dialog": "form", "status": "statusbar", "list": "list",
    "listitem": "listitem",
}
ROLES = [
    "button", "cell", "checkbox", "column", "combobox", "container",
    "contextmenu", "datetime", "desktop", "form", "grip", "host",
    "indicator", "link", "list", "listitem", "menubar", "menuitem",
    "numberpicker", "picture", "progressbar", "radiobutton", "row",
    "scrollbar", "separator", "slider", "statusbar", "table", "tabpage",
    "tabpagelist", "text", "tittlebar", "toolbar", "tooltip", "tree",
    "treeiem", "element",
]

SURFACE_JS = """(() => {
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const counts = {};
  %s.forEach((role) => { counts[role] = 0; });
  const items = [];
  for (const el of document.querySelectorAll("*")) {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    let role = null;
    if (explicit && ariaRoles[explicit]) role = ariaRoles[explicit];
    else if (tag === "input") role = inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    else if (htmlRoles[tag]) role = htmlRoles[tag];
    if (!role || counts[role] === undefined) continue;
    counts[role] += 1;
    if (["button", "link", "checkbox", "radiobutton", "combobox", "text", "menuitem", "tabpage", "slider", "numberpicker", "datetime"].includes(role)) {
      const r = el.getBoundingClientRect();
      items.push({
        role, tag,
        name: (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80),
        id: el.id || "",
        visible: r.width > 0 && r.height > 0,
        disabled: !!el.disabled,
        rect: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)],
      });
    }
  }
  const types = Object.keys(counts).filter((role) => counts[role] > 0);
  return {
    path: location.pathname, title: document.title,
    elements: types.reduce((sum, role) => sum + counts[role], 0),
    elementTypes: types.length,
    counts: Object.fromEntries(types.map((role) => [role, counts[role]])),
    actionable: items.slice(0, 300),
  };
})()""" % (json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES),
           json.dumps(ARIA_ROLES), json.dumps(ROLES))


PATH_JS = """((role, text) => {
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const roleOf = (el) => {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    if (explicit && ariaRoles[explicit]) return ariaRoles[explicit];
    if (tag === "input") return inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    return htmlRoles[tag] || "element";
  };
  const nameOf = (el) => (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80);
  let target = null;
  for (const el of document.querySelectorAll("*")) {
    if (roleOf(el) === role && nameOf(el).toLowerCase().includes(text)) { target = el; break; }
  }
  if (!target) return null;
  const chain = [];
  for (let el = target; el && el !== document.documentElement; el = el.parentElement) {
    chain.unshift({
      role: roleOf(el), tag: (el.tagName || "").toLowerCase(),
      name: nameOf(el).slice(0, 40), id: el.id || "",
    });
  }
  return chain;
})(%s, %s)"""


SYNONYMS = {
    "espiar": ["spy", "inspect", "watch"],
    "spy": ["espiar", "inspect"],
    "evento": ["event", "events"],
    "eventos": ["events", "event"],
    "events": ["eventos", "saved"],
    "salvo": ["saved"],
    "salvos": ["saved"],
    "buscar": ["search", "find"],
    "pesquisar": ["search"],
    "search": ["buscar", "pesquisar"],
    "entrar": ["sign in", "login", "enter"],
    "login": ["sign in", "entrar"],
    "sair": ["sign out", "logout", "exit", "close"],
    "fechar": ["close", "dismiss"],
    "abrir": ["open"],
    "enviar": ["send", "submit"],
    "send": ["enviar"],
    "parar": ["stop", "cancel"],
    "stop": ["parar"],
    "cancelar": ["cancel"],
    "rodar": ["run", "start", "play"],
    "run": ["rodar", "executar"],
    "executar": ["run"],
    "editar": ["edit"],
    "edit": ["editar"],
    "apagar": ["delete", "remove"],
    "delete": ["apagar", "excluir"],
    "excluir": ["delete"],
    "salvar": ["save"],
    "save": ["salvar"],
    "pergunta": ["question", "ask"],
    "ask": ["perguntar", "question"],
    "mensagem": ["message"],
    "message": ["mensagem"],
    "preco": ["price", "pricing"],
    "pricing": ["preco", "preços"],
    "produto": ["product", "products"],
    "products": ["produtos"],
    "recurso": ["resource", "resources"],
    "resources": ["recursos"],
    "solucao": ["solution", "solutions"],
    "solutions": ["soluções"],
    "empresa": ["company", "companies"],
    "companies": ["empresas"],
    "inicio": ["home", "start"],
    "home": ["inicio"],
    "voltar": ["back"],
    "continuar": ["continue", "next"],
    "proximo": ["next"],
    "anterior": ["previous", "back"],
    "confirmar": ["confirm", "ok"],
    "comprar": ["buy", "purchase"],
    "baixar": ["download"],
    "download": ["baixar"],
}

HEAL_JS = """((role, text, synonyms) => {
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const roleOf = (el) => {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    if (explicit && ariaRoles[explicit]) return ariaRoles[explicit];
    if (tag === "input") return inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    return htmlRoles[tag] || "element";
  };
  const nameOf = (el) => (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80);
  const tokens = text.split(/[^a-z0-9]+/).filter(Boolean);
  synonyms = synonyms || [];
  const scored = [];
  for (const el of document.querySelectorAll("*")) {
    const r = el.getBoundingClientRect();
    if (r.width === 0 || r.height === 0) continue;
    const name = nameOf(el);
    if (!name) continue;
    const lower = name.toLowerCase();
    let score = 0;
    if (roleOf(el) === role) score += 40;
    if (lower === text) score += 60;
    else if (lower.includes(text)) score += 45;
    else score += tokens.filter((tok) => lower.includes(tok)).length * 15;
    if (synonyms.some((syn) => lower === syn || lower.includes(syn))) score += 50;
    if (score >= 40) scored.push({ role: roleOf(el), name, score,
      rect: [Math.round(r.x), Math.round(r.y), Math.round(r.width), Math.round(r.height)] });
  }
  return scored.sort((a, b) => b.score - a.score).slice(0, 5);
})(%s, %s, %s)"""

RECORD_JS = """(() => {
  if (window.__record) return "already";
  window.__record = [];
  const htmlRoles = %s;
  const inputRoles = %s;
  const ariaRoles = %s;
  const roleOf = (el) => {
    const tag = (el.tagName || "").toLowerCase();
    const explicit = el.getAttribute && el.getAttribute("role");
    if (explicit && ariaRoles[explicit]) return ariaRoles[explicit];
    if (tag === "input") return inputRoles[(el.getAttribute("type") || "text").toLowerCase()] || "text";
    return htmlRoles[tag] || "element";
  };
  const nameOf = (el) => (el.getAttribute("aria-label") || el.innerText || el.value || el.title || "").trim().slice(0, 80);
  window.__recordClick = (event) => {
    const el = event.target.closest("button, a, input, select, textarea, [role]") || event.target;
    window.__record.push({ action: "click", role: roleOf(el), text: nameOf(el) });
  };
  window.__recordKey = (event) => {
    if (event.key === "Enter" || event.key === "Tab" || event.key === "Escape") {
      window.__record.push({ action: "key", key: event.key });
    }
  };
  document.addEventListener("click", window.__recordClick, true);
  document.addEventListener("keydown", window.__recordKey, true);
  return "recording";
})()""" % (json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES), json.dumps(ARIA_ROLES))


CHAT_CATALOG_JS = """(() => {
  const clean = (value) => (value || "").replace(/\\s+/g, " ").trim().slice(0, 240);
  const nameOf = (el) => clean(el.getAttribute("aria-label") || el.innerText || el.placeholder || el.title || "");
  const rectOf = (el) => {
    const rect = el.getBoundingClientRect();
    return [Math.round(rect.x), Math.round(rect.y),
            Math.round(rect.width), Math.round(rect.height)];
  };
  const attrsOf = (el) => {
    const wanted = ["data-testid", "aria-label", "aria-expanded",
      "aria-controls", "aria-haspopup", "aria-current", "data-state",
      "role", "tabindex", "href", "title"];
    const attrs = {};
    for (const name of wanted) {
      const value = el.getAttribute(name);
      if (value !== null) attrs[name] = value.slice(0, 200);
    }
    return attrs;
  };
  const describe = (el) => el ? {
    tag: (el.tagName || "").toLowerCase(),
    role: el.getAttribute("role"),
    name: nameOf(el),
    attrs: attrsOf(el),
    rect: rectOf(el),
    visible: rectOf(el)[2] > 0 && rectOf(el)[3] > 0,
  } : null;
  const byTestId = (id) => document.querySelector(
    '[data-testid="' + id + '"]');
  const trigger = byTestId("hatch-chat-switcher-trigger") ||
    [...document.querySelectorAll("button,[role=button]")].find((el) =>
      nameOf(el).startsWith("Chats") &&
      nameOf(el).includes("Open chat and side chats"));
  const dialogId = trigger && trigger.getAttribute("aria-controls");
  const dialog = dialogId ? document.getElementById(dialogId) : null;
  const scope = dialog || document;
  const sideButton = [...scope.querySelectorAll("button,[role=button]")]
    .find((el) => nameOf(el) === "Side chats") || null;
  const sideRegionId = sideButton && sideButton.getAttribute("aria-controls");
  const sideRegion = sideRegionId
    ? document.getElementById(sideRegionId) : null;
  let rows = [...scope.querySelectorAll('[data-testid="hatch-thread-row"]')];
  if (!rows.length && dialog) {
    rows = [...dialog.querySelectorAll('[role=button]')]
      .filter((el) => !["Side chats", "New side chat",
        "Side chat options"].includes(nameOf(el)));
  }
  const searchInput = scope.querySelector(
    'input[type="search"],input[placeholder="Search"]');
  const buttonByName = (name) =>
    [...document.querySelectorAll("button,[role=button]")]
      .find((el) => nameOf(el) === name) || null;
  const backToList = buttonByName("Back to chat list");
  const backToMain = buttonByName("Back to main chat");
  const archivedButton = buttonByName("Show archived chats");
  const composer = document.querySelector(
    'textarea[aria-label="Message"],textarea[placeholder="Message"]');
  const dialogText = dialog ? clean(dialog.innerText) : "";
  const view = location.pathname === "/thread/new" ? "new_thread"
    : backToList || dialogText.includes("No archived chats") ? "archived"
    : trigger && trigger.getAttribute("aria-expanded") === "true" ? "list"
    : backToMain ? "thread" : "closed";
  const chats = rows.map((el, index) => {
    const item = describe(el);
    return {
      index,
      kind: item.name === "Main chat" ? "main" : "side",
      name: item.name,
      current: item.attrs["aria-current"] === "page",
      tag: item.tag,
      role: item.role,
      attrs: item.attrs,
      rect: item.rect,
      visible: item.visible,
    };
  });
  return {
    url: location.href,
    title: document.title,
    window: {
      screenX: Math.round(window.screenX),
      screenY: Math.round(window.screenY),
      outerWidth: Math.round(window.outerWidth),
      outerHeight: Math.round(window.outerHeight),
      innerWidth: Math.round(window.innerWidth),
      innerHeight: Math.round(window.innerHeight),
    },
    view,
    trigger: describe(trigger),
    expanded: !!trigger &&
      trigger.getAttribute("aria-expanded") === "true",
    dialog: dialog ? {
      id: dialog.id,
      role: dialog.getAttribute("role"),
      name: nameOf(dialog),
      text: clean(dialog.innerText),
      rect: rectOf(dialog),
    } : null,
    controls: {
      search: describe(searchInput),
      options: describe(byTestId("hatch-side-chats-options")),
      sideChats: describe(sideButton),
      newSideChat: describe(byTestId("hatch-chat-compose")),
      archived: describe(archivedButton),
      backToList: describe(backToList),
      backToMain: describe(backToMain),
      composer: describe(composer),
    },
    filter: {
      search: searchInput ? searchInput.value : null,
      archived: view === "archived",
      empty: dialogText.includes("No archived chats") ||
        dialogText.includes("Start a side chat"),
    },
    sideChatsExpanded: !!sideButton &&
      sideButton.getAttribute("aria-expanded") === "true",
    sideRegion: sideRegion ? {
      id: sideRegion.id,
      role: sideRegion.getAttribute("role"),
      text: clean(sideRegion.innerText),
      rect: rectOf(sideRegion),
    } : null,
    chats,
    counts: {
      total: chats.length,
      main: chats.filter((chat) => chat.kind === "main").length,
      side: chats.filter((chat) => chat.kind === "side").length,
      current: chats.filter((chat) => chat.current).length,
    },
  };
})()"""


def _click_catalog_item(cdp, item):
    rect = item["rect"]
    x = rect[0] + rect[2] / 2
    y = rect[1] + rect[3] / 2
    for event_type in ("mouseMoved", "mousePressed", "mouseReleased"):
        cdp.call("Input.dispatchMouseEvent", {
            "type": event_type, "x": x, "y": y,
            "button": "left", "clickCount": 1})
    time.sleep(0.6)


def chat_catalog(cdp):
    state = cdp.evaluate(CHAT_CATALOG_JS)
    steps = []
    if state.get("trigger") and not state.get("expanded"):
        _click_catalog_item(cdp, state["trigger"])
        steps.append("expand_chat_switcher")
        state = cdp.evaluate(CHAT_CATALOG_JS)
    side_button = (state.get("controls") or {}).get("sideChats")
    if side_button and not state.get("sideChatsExpanded"):
        _click_catalog_item(cdp, side_button)
        steps.append("expand_side_chats")
        state = cdp.evaluate(CHAT_CATALOG_JS)
    state["steps"] = steps
    state["target"] = getattr(cdp, "target", None)
    state["ok"] = bool(state.get("trigger") and state.get("expanded"))
    return state


def _wait_chat_state(cdp, predicate, seconds=8.0):
    deadline = time.monotonic() + seconds
    state = cdp.evaluate(CHAT_CATALOG_JS)
    while not predicate(state) and time.monotonic() < deadline:
        time.sleep(0.4)
        state = cdp.evaluate(CHAT_CATALOG_JS)
    return state


def chat_new(cdp):
    before = chat_catalog(cdp)
    steps = list(before.get("steps") or [])
    if before.get("view") == "new_thread":
        return {"ok": True, "already": True, "before": before,
                "after": before, "steps": steps, "hold": True,
                "target": getattr(cdp, "target", None)}
    if before.get("view") == "archived":
        back = (before.get("controls") or {}).get("backToList")
        if not back:
            return {"ok": False, "error": "archived_back_not_found",
                    "before": before, "steps": steps, "hold": True,
                    "target": getattr(cdp, "target", None)}
        _click_catalog_item(cdp, back)
        steps.append("back_to_chat_list")
        before = chat_catalog(cdp)
        steps.extend(before.get("steps") or [])
    search = (before.get("filter") or {}).get("search")
    if search:
        return {"ok": False, "error": "filter_not_empty",
                "filter": before.get("filter"), "before": before,
                "steps": steps, "hold": True,
                "target": getattr(cdp, "target", None)}
    new_button = (before.get("controls") or {}).get("newSideChat")
    if not new_button:
        return {"ok": False, "error": "new_side_chat_not_found",
                "before": before, "steps": steps, "hold": True,
                "target": getattr(cdp, "target", None)}
    _click_catalog_item(cdp, new_button)
    steps.append("new_side_chat")
    after = _wait_chat_state(
        cdp, lambda state: state.get("view") == "new_thread")
    after["target"] = getattr(cdp, "target", None)
    return {"ok": after.get("view") == "new_thread",
            "already": False, "before": before, "after": after,
            "steps": steps, "hold": True,
            "target": getattr(cdp, "target", None)}


COMPOSER_JS = """(() => {
  const clean = (value) =>
    (value || "").replace(/\\s+/g, " ").trim().slice(0, 160);
  const nameOf = (el) => clean(el.getAttribute("aria-label") ||
    el.innerText || el.placeholder || el.title || "");
  const rectOf = (el) => {
    const rect = el.getBoundingClientRect();
    return [Math.round(rect.x), Math.round(rect.y),
            Math.round(rect.width), Math.round(rect.height)];
  };
  const composer = document.querySelector(
    'textarea[aria-label="Message"],textarea[placeholder="Message"]');
  const buttons = [...document.querySelectorAll("button,[role=button]")]
    .map((el) => ({name: nameOf(el), rect: rectOf(el),
      disabled: !!el.disabled}))
    .filter((item) => item.rect[2] > 0 && item.rect[3] > 0);
  return {
    url: location.href,
    title: document.title,
    composer: composer ? {rect: rectOf(composer),
      value: composer.value} : null,
    send: buttons.find((item) =>
      ["Send", "Send message"].includes(item.name)) || null,
    buttons,
  };
})()"""


def chat_send(cdp, message):
    before = cdp.evaluate(COMPOSER_JS)
    if not before.get("composer"):
        return {"ok": False, "error": "composer_not_found",
                "before": before, "hold": True,
                "target": getattr(cdp, "target", None)}
    _click_catalog_item(cdp, before["composer"])
    cdp.call("Input.insertText", {"text": message})
    time.sleep(0.6)
    typed = cdp.evaluate(COMPOSER_JS)
    if typed.get("send") and not typed["send"].get("disabled"):
        _click_catalog_item(cdp, typed["send"])
        method = "send_button"
    else:
        for event_type in ("keyDown", "keyUp"):
            cdp.call("Input.dispatchKeyEvent", {
                "type": event_type, "key": "Enter", "code": "Enter",
                "windowsVirtualKeyCode": 13, "nativeVirtualKeyCode": 13})
        method = "enter"
    deadline = time.monotonic() + 12.0
    after = cdp.evaluate(COMPOSER_JS)
    while time.monotonic() < deadline:
        composer = after.get("composer") or {}
        if after.get("url") != before.get("url"):
            break
        if not str(before.get("url") or "").endswith("/thread/new") and \
                not composer.get("value"):
            break
        time.sleep(0.4)
        after = cdp.evaluate(COMPOSER_JS)
    sent = after.get("url") != before.get("url") or (
        not str(before.get("url") or "").endswith("/thread/new") and
        not (after.get("composer") or {}).get("value"))
    return {"ok": bool(sent), "method": method, "before": before,
            "typed": typed, "after": after, "hold": True,
            "target": getattr(cdp, "target", None)}


def chat_open(cdp, name):
    before = chat_catalog(cdp)
    steps = list(before.get("steps") or [])
    if before.get("view") == "archived":
        back = (before.get("controls") or {}).get("backToList")
        if not back:
            return {"ok": False, "error": "archived_back_not_found",
                    "before": before, "steps": steps, "hold": True,
                    "target": getattr(cdp, "target", None)}
        _click_catalog_item(cdp, back)
        steps.append("back_to_chat_list")
        before = chat_catalog(cdp)
        steps.extend(before.get("steps") or [])
    search = (before.get("controls") or {}).get("search")
    if not search:
        return {"ok": False, "error": "search_filter_not_found",
                "before": before, "steps": steps, "hold": True,
                "target": getattr(cdp, "target", None)}
    _click_catalog_item(cdp, search)
    for event_type in ("keyDown", "keyUp"):
        cdp.call("Input.dispatchKeyEvent", {
            "type": event_type, "key": "a", "code": "KeyA",
            "modifiers": 2, "windowsVirtualKeyCode": 65,
            "nativeVirtualKeyCode": 65})
    cdp.call("Input.insertText", {"text": name})
    steps.append("filter_search")
    filtered = _wait_chat_state(
        cdp,
        lambda state: (state.get("filter") or {}).get("search") == name
        and any(chat.get("name") == name
                for chat in state.get("chats") or []),
        seconds=6.0)
    exact = [chat for chat in filtered.get("chats") or []
             if chat.get("name") == name]
    if len(exact) != 1 and not filtered.get("chats"):
        search = (filtered.get("controls") or {}).get("search") or search
        _click_catalog_item(cdp, search)
        for event_type in ("keyDown", "keyUp"):
            cdp.call("Input.dispatchKeyEvent", {
                "type": event_type, "key": "a", "code": "KeyA",
                "modifiers": 2, "windowsVirtualKeyCode": 65,
                "nativeVirtualKeyCode": 65})
            cdp.call("Input.dispatchKeyEvent", {
                "type": event_type, "key": "Backspace",
                "code": "Backspace", "windowsVirtualKeyCode": 8,
                "nativeVirtualKeyCode": 8})
        steps.append("filter_cleared_after_empty")
        filtered = _wait_chat_state(
            cdp,
            lambda state: not (state.get("filter") or {}).get("search")
            and any(chat.get("name") == name
                    for chat in state.get("chats") or []),
            seconds=6.0)
        exact = [chat for chat in filtered.get("chats") or []
                 if chat.get("name") == name]
    if len(exact) != 1:
        return {"ok": False, "error": "filtered_chat_not_unique",
                "before": before, "filtered": filtered,
                "exact": exact, "steps": steps, "hold": True,
                "target": getattr(cdp, "target", None)}
    was_current = bool(exact[0].get("current"))
    _click_catalog_item(cdp, exact[0])
    steps.append("open_filtered_chat")
    after = _wait_chat_state(
        cdp,
        lambda state: state.get("url") != before.get("url")
        or any(chat.get("name") == name and chat.get("current")
               for chat in state.get("chats") or []),
        seconds=8.0)
    after["target"] = getattr(cdp, "target", None)
    return {"ok": after.get("url") != before.get("url") or was_current or
            any(chat.get("name") == name and chat.get("current")
                for chat in after.get("chats") or []),
            "before": before, "filtered": filtered, "after": after,
            "steps": steps, "hold": True,
            "target": getattr(cdp, "target", None)}


def heal_candidates(cdp, role, text):
    expanded = []
    for token in re.split(r"[^a-z0-9]+", text.lower()):
        expanded.extend(SYNONYMS.get(token, []))
    expanded.extend(SYNONYMS.get(text.lower(), []))
    return cdp.evaluate(HEAL_JS % (
        json.dumps(HTML_ROLES), json.dumps(INPUT_ROLES),
        json.dumps(ARIA_ROLES), json.dumps(role), json.dumps(text),
        json.dumps(sorted(set(expanded)))))


def surface(cdp):
    return cdp.evaluate(SURFACE_JS)
