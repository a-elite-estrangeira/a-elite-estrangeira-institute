from __future__ import annotations

import json
import re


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
