defmodule AEliteEstrangeiraWeb.Plugs.ThemeBoot do
  @moduledoc false

  @behaviour Plug

  import Plug.Conn

  @cookie "site-theme"
  @legacy_cookie "elite-academy-theme"
  @preferences ["dark", "light"]
  @default "dark"

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    conn = fetch_cookies(conn)
    preference = preference(conn.cookies[@cookie] || conn.cookies[@legacy_cookie])

    conn
    |> assign(:theme_preference, preference)
    |> assign(:theme_class, theme_class(preference))
  end

  def cookie, do: @cookie

  def preference(value) when value in @preferences, do: value
  def preference(_value), do: @default

  def theme_class("light"), do: "light-theme"
  def theme_class(_preference), do: "dark-theme"

  @sensor_js "\r\n" <>
               ~S"""
               (function () {
                 "use strict";
                 const root = document.documentElement;
                 const storageKey = "site-theme";
                 const legacyStorageKey = "elite-academy-theme";
                 const media = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;
                 let preference = "dark";
                 try {
                   const legacy = window.localStorage.getItem(legacyStorageKey);
                   const saved = window.localStorage.getItem("zeit-theme") || window.localStorage.getItem(storageKey) || legacy;
                   if (legacy) { window.localStorage.setItem(storageKey, legacy); window.localStorage.removeItem(legacyStorageKey); document.cookie = legacyStorageKey + "=; path=/; max-age=0; samesite=lax"; }
                   if (saved === "system" || saved === "dark" || saved === "light") preference = saved;
                 } catch (_) {}
                 function applyTheme() {
                   const resolved = preference === "system"
                     ? (media && media.matches ? "dark" : "light")
                     : preference;
                   root.classList.toggle("dark-theme", resolved === "dark");
                   root.classList.toggle("light-theme", resolved === "light");
                   root.classList.toggle("dark", resolved === "dark");
                   root.classList.toggle("light", resolved === "light");
                   root.style.colorScheme = resolved;
                   root.style.backgroundColor = resolved === "dark" ? "#000" : "#fff";
                   document.querySelectorAll(".pricing-scope, .sales-scope, .enterprise-scope").forEach(function (el) {
                     el.classList.toggle("dark-theme", resolved === "dark");
                     el.classList.toggle("light-theme", resolved === "light");
                     el.classList.toggle("dark", resolved === "dark");
                   });
                   const radios = document.querySelectorAll('fieldset.theme-switcher_root__DrzBE input[type="radio"]');
                   radios.forEach(function (radio) { radio.checked = radio.value === preference; });
                 }
                 applyTheme();
                 try { document.cookie = storageKey + "=" + (preference === "system" ? (media && media.matches ? "dark" : "light") : preference) + "; path=/; max-age=31536000; samesite=lax"; } catch (_) {}
                 const syncedScopes = new WeakSet();
                 function syncNewScopes() {
                   const resolved = preference === "system"
                     ? (media && media.matches ? "dark" : "light")
                     : preference;
                   document.querySelectorAll(".pricing-scope, .sales-scope, .enterprise-scope").forEach(function (el) {
                     if (syncedScopes.has(el)) return;
                     syncedScopes.add(el);
                     el.classList.toggle("dark-theme", resolved === "dark");
                     el.classList.toggle("light-theme", resolved === "light");
                     el.classList.toggle("dark", resolved === "dark");
                   });
                 }
                 let navPinned = false;
                 function pinNavEarly() {
                   if (navPinned) return;
                   const ul = document.querySelector("[data-context-highlight-variant='header-nav']");
                   if (!ul) return;
                   if (ul.style.getPropertyValue("--context-highlight-width")) { navPinned = true; return; }
                   const active = ul.querySelector("a[aria-current='page']");
                   if (!active) return;
                   const cr = ul.getBoundingClientRect();
                   const tr = active.getBoundingClientRect();
                   if (!tr.width) return;
                   ul.querySelectorAll("[data-context-highlight-active]").forEach(function (el) {
                     if (el !== active) el.removeAttribute("data-context-highlight-active");
                   });
                   ul.style.setProperty("--context-highlight-x", (tr.left - cr.left + ul.scrollLeft).toFixed(2) + "px");
                   ul.style.setProperty("--context-highlight-y", (tr.top - cr.top + ul.scrollTop).toFixed(2) + "px");
                   ul.style.setProperty("--context-highlight-width", tr.width.toFixed(2) + "px");
                   ul.style.setProperty("--context-highlight-height", tr.height.toFixed(2) + "px");
                   ul.setAttribute("data-context-highlight-visible", "true");
                   active.setAttribute("data-context-highlight-active", "true");
                   navPinned = true;
                 }
                 function onBirth() {
                   syncNewScopes();
                   pinNavEarly();
                 }
                 const scopeWatcher = new MutationObserver(onBirth);
                 scopeWatcher.observe(document, { childList: true, subtree: true });
                 function connect() {
                   const fieldset = document.querySelector("fieldset.theme-switcher_root__DrzBE");
                   if (fieldset) {
                     fieldset.addEventListener("change", function (event) {
                       const target = event.target;
                       if (!(target instanceof HTMLInputElement) || !target.checked) return;
                       if (!["system", "dark", "light"].includes(target.value)) return;
                       preference = target.value;
                       try { window.localStorage.setItem("zeit-theme", preference); window.localStorage.setItem(storageKey, preference); document.cookie = storageKey + "=" + (preference === "system" ? (media && media.matches ? "dark" : "light") : preference) + "; path=/; max-age=31536000; samesite=lax"; } catch (_) {}
                       applyTheme();
                     });
                   }
                   const footer = document.querySelector("footer");
                   if (footer) {
                     function keepPlaceholderHere(event) {
                       const target = event.target;
                       const link = target instanceof Element ? target.closest('a[data-placeholder-link="true"]') : null;
                       if (link && footer.contains(link)) event.preventDefault();
                     }
                     footer.addEventListener("click", keepPlaceholderHere, true);
                     footer.addEventListener("auxclick", keepPlaceholderHere, true);
                   }
                   applyTheme();
                   scopeWatcher.disconnect();
                 }
                 if (document.readyState === "loading") {
                   document.addEventListener("DOMContentLoaded", connect, { once: true });
                 } else {
                   connect();
                 }
                 if (media) {
                   const syncSystem = function () { if (preference === "system") applyTheme(); };
                   if (media.addEventListener) media.addEventListener("change", syncSystem);
                   else if (media.addListener) media.addListener(syncSystem);
                 }

                 function resyncFromStorage() {
                   let saved = null;
                   try { saved = window.localStorage.getItem("zeit-theme") || window.localStorage.getItem(storageKey); } catch (_) {}
                   if (saved === "system" || saved === "dark" || saved === "light") preference = saved;
                   applyTheme();
                 }
                 window.ThemeResync = resyncFromStorage;
                 window.addEventListener("storage", function (event) {
                   if (event.key === "zeit-theme" || event.key === storageKey || event.key === null) resyncFromStorage();
                 });
                 window.addEventListener("pageshow", resyncFromStorage);
                 document.addEventListener("visibilitychange", function () {
                   if (!document.hidden) resyncFromStorage();
                 });
                 window.addEventListener("focus", resyncFromStorage);
                 window.addEventListener("message", function (event) {
                   if (event.origin === window.location.origin && event.data && event.data.type === "theme-sync") resyncFromStorage();
                 });
                 const askAiPanel = () => document.querySelector("[data-ask-ai-panel]");
                 let askAiOpenedAt = 0;
                 let askAiUserTapped = false;
                 document.addEventListener("pointerdown", function (event) {
                   const p = askAiPanel();
                   if (p && event.target instanceof Element && p.contains(event.target) &&
                       event.target.closest("input, textarea")) askAiUserTapped = true;
                 }, true);
                 new MutationObserver(function () {
                   if (!document.documentElement.hasAttribute("data-ask-ai-open")) return;
                   askAiOpenedAt = Date.now();
                   askAiUserTapped = false;
                   const p = askAiPanel();
                   if (p) [0, 60, 180].forEach(function (ms) {
                     setTimeout(function () { p.scrollTop = 0; }, ms);
                   });
                 }).observe(document.documentElement, { attributes: true, attributeFilter: ["data-ask-ai-open"] });
                 document.addEventListener("focusin", function (event) {
                   if (!askAiOpenedAt || Date.now() - askAiOpenedAt > 900 || askAiUserTapped) return;
                   if (!(window.matchMedia && window.matchMedia("(pointer: coarse)").matches)) return;
                   const el = event.target;
                   const p = askAiPanel();
                   if (!p || !(el instanceof Element) || !p.contains(el)) return;
                   if (!el.closest("input, textarea")) return;
                   el.blur();
                   p.scrollTop = 0;
                 }, true);

                 const menuTriggerOpen = (t) => t.getAttribute("aria-expanded") === "true" ||
                   t.getAttribute("data-state") === "open";
                 document.addEventListener("focus", function (event) {
                   if (!(event.target instanceof Element)) return;
                   if (!event.target.matches("button.navigation-menu_trigger__AmZ48")) return;
                   if (menuTriggerOpen(event.target)) {
                     event.stopPropagation();
                     event.stopImmediatePropagation();
                   }
                 }, true);
                 document.addEventListener("click", function (event) {
                   if (!(event.target instanceof Element)) return;
                   const trigger = event.target.closest("button.navigation-menu_trigger__AmZ48");
                   if (!trigger) return;
                   if (menuTriggerOpen(trigger)) {
                     event.preventDefault();
                     event.stopPropagation();
                     event.stopImmediatePropagation();
                   }
                 }, true);

                 if (window.location.pathname === "/" || window.location.pathname === "/index.html") {
                   window.__earlyNav = window.__earlyNav || [];
                   document.addEventListener("click", function (event) {
                     if (window.__routerReady) return;
                     const t = event.target;
                     const link = t instanceof Element && t.closest ? t.closest("a[data-target]") : null;
                     if (!link) return;
                     const target = link.getAttribute("data-target");
                     if (target !== "/pricing" && target !== "/contact/sales" && target !== "/enterprise") return;
                     event.preventDefault();
                     event.stopPropagation();
                     window.__earlyNav.push(target);
                   }, true);
                 }
               })();
               """

  @sensor_data_uri "data:text/javascript;base64," <> Base.encode64(@sensor_js)

  def sensor_js, do: @sensor_js

  def sensor_data_uri, do: @sensor_data_uri
end
