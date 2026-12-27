defmodule AEliteEstrangeiraWeb.SpaRouter do
  @moduledoc """
  Server-owned SPA navigation: every decision the shell router makes
  (home and account views, sign-up types, history and storage keys,
  top-level full pages, frame paths, selectors, theme hand-off and
  warm-up timings) is Elixir data in this module. The served
  JavaScript is generated here: the policy above plus a sensor and
  actuator script that only senses DOM, history and storage events
  and applies those decisions. The route inventory itself stays in
  AEliteEstrangeiraWeb.RouteState (window.ELITE_SPA_STATE); this
  module assigns window.ELITE_SPA_POLICY and then runs the actuator.
  There is no manual spa-router.js source to keep in sync: the file
  under PngJO0wdxtkk62UquYTDdD5PuSRc4ANAE/Fpmyx3bEwm7f4EoUyPx-jTAjYqY75Diho remains only as a pointer
  while the esbuild and
  hashed-script lists still name it.
  """

  @policy %{
    homeId: "home",
    homeAliasPath: "/home",
    homeHash: "#home",
    rootPath: "/",
    internalMarkerId: "muse-internal",
    localShellHosts: ["localhost", "127.0.0.1"],
    mountId: "elite-spa-mount",
    frameHostId: "elite-frame-host",
    accountCssId: "elite-spa-account-css",
    accountClass: "elite-account-spa-active",
    accountHostId: "elite-account-spa-host",
    accountGlobal: "EliteAccountSPA",
    loginView: "login",
    signupView: "signup",
    accountViews: ["login", "signup"],
    accountContent: "account",
    accountPaths: %{
      login: ["/login", "/login.html"],
      signup: ["/signup", "/signup.html"],
      home: ["/"]
    },
    accountFallbackPaths: %{login: "/login", signup: "/signup"},
    signupTipos: ["pessoal", "crianca", "empresa"],
    signupTipoParam: "tipo",
    historyKeys: %{
      route: "eliteRoute",
      accountView: "eliteAccountView",
      signupTipo: "eliteSignupTipo"
    },
    storage: %{signupTipoKey: "eliteSignupTipo"},
    theme: %{
      storageKey: "zeit-theme",
      resyncGlobal: "EliteThemeResync",
      setterGlobal: "setSiteTheme"
    },
    topLevelFullPages: ["/illuminati-mission-control"],
    framePaths: %{
      "/pricing" => "pricing",
      "/pricing.html" => "pricing",
      "/sales.html" => "sales",
      "/contact/sales" => "sales",
      "/enterprise" => "enterprise",
      "/enterprise.html" => "enterprise"
    },
    scopeClasses: ["elite-pricing-scope", "elite-sales-scope"],
    themeClasses: ["dark", "dark-theme", "light-theme"],
    selectors: %{
      main: "main",
      footer: "footer",
      routeTarget: "a[data-elite-target]",
      currentRouteTarget: "a[data-elite-target][aria-current]",
      navTrigger: ".navigation-menu_trigger__AmZ48",
      accountMenus: "#profile-menu, [role=\"menu\"]",
      anchorsWithHref: "a[href]",
      accountTagged: "[data-elite-account-view], [data-elite-account-tipo]",
      highlightNav: "[data-context-highlight-variant='header-nav']",
      highlightActive: "a[aria-current='page']",
      highlightMarked: "[data-context-highlight-active]"
    },
    dataAttributes: %{
      target: "data-elite-target",
      accountView: "data-elite-account-view",
      accountTipo: "data-elite-account-tipo",
      routeJs: "data-elite-route-js"
    },
    ariaCurrentAttribute: "aria-current",
    ariaCurrentValue: "page",
    highlightVisibleAttribute: "data-context-highlight-visible",
    highlightActiveAttribute: "data-context-highlight-active",
    highlightVisibleValue: "true",
    highlightHiddenValue: "false",
    highlightVars: %{
      x: "--context-highlight-x",
      y: "--context-highlight-y",
      width: "--context-highlight-width",
      height: "--context-highlight-height"
    },
    tabIndexAttribute: "tabindex",
    tabIndexValue: "0",
    pointerCursor: "pointer",
    activationKeys: ["Enter", " "],
    dragNotice: %{
      breakpointPx: 1024,
      selector: "div#elite-original-drag-notice",
      zIndex: 2_147_483_001
    },
    frameHostCss: "position:fixed;inset:0;z-index:2147481000;display:none;",
    frameCss: "border:0;width:100%;height:100%;display:none;background:inherit;",
    frameFallbackBackground: "#fff",
    backoffGlobal: "__eliteBackoff",
    routeInitGlobal: "ELITE_ROUTE_INIT",
    routerReadyGlobal: "__eliteRouterReady",
    earlyNavGlobal: "__eliteEarlyNav",
    messageTypes: %{nav: "elite-nav", framePath: "elite-frame-path"},
    settleFrameMs: [120, 500, 1500],
    warmRoutesIdleTimeoutMs: 3000,
    warmRoutesFallbackMs: 1500,
    warmFramesDelayMs: 600,
    warmFramesIdleTimeoutMs: 4000,
    warmFramesFallbackMs: 2500
  }

  @actuator """
  /* A Elite Estrangeira: SPA router (WhatsApp pattern).
   * The app shell (header + footer) never reloads. Navigation links are
   * routes: this router swaps only the page region (the elements between
   * the header wrapper and the footer inside the content column), updates
   * the document title and keeps the address bar on the root. The route
   * inventory lives in Elixir (window.ELITE_SPA_STATE) and every
   * navigation decision lives in Elixir too (window.ELITE_SPA_POLICY,
   * AEliteEstrangeiraWeb.SpaRouter); this generated actuator only
   * senses DOM, history and storage events and applies those decisions.
   * Back/Forward work through the History API, the same pattern the docs
   * SPA in the main bundle already uses. Route items carry no href at
   * all, only a data-elite-target attribute, so the browser status bar
   * never reveals a destination on hover.
   */
  (() => {
    "use strict";
    var POLICY = window.ELITE_SPA_POLICY; if (!POLICY) return; if (document.getElementById(POLICY.internalMarkerId)) return; var state = window.ELITE_SPA_STATE;
    if (!state || !state.routes) return;
    var byId = {};
    var byPath = {};
    state.routes.forEach(function (route) {
      byId[route.id] = route;
      byPath[route.path] = route;
    });
    byPath[POLICY.homeAliasPath] = byId[POLICY.homeId];

    var main = document.querySelector(POLICY.selectors.main);
    if (!main) return;
    var column = main.parentElement;
    var headerWrap = column.children[0];
    var footerEl = column.querySelector(POLICY.selectors.footer);
    var footerWrap = null;
    var region = [];
    for (var i = 0; i < column.children.length; i++) {
      var el = column.children[i];
      if (footerEl && (el === footerEl || el.contains(footerEl))) footerWrap = el;
      if (el !== headerWrap && el !== footerWrap) region.push(el);
    }
    if (!region.length) return;
    /* The app chrome: header, footer and the left rail. A route that has
     * no content yet does not keep the chrome (Kaua's rule, after the
     * Pricing/Enterprise model): it renders as the themed empty page
     * only, like the standalone shells. Home restores everything. */
    var rail = null;
    var flexRoot = column.parentElement;
    if (flexRoot) {
      for (var j = 0; j < flexRoot.children.length; j++) {
        if (flexRoot.children[j] !== column) rail = flexRoot.children[j];
      }
    }
    var chrome = [headerWrap, footerWrap, rail].filter(Boolean);

    var mount = document.createElement("div");
    mount.id = POLICY.mountId;
    mount.style.display = "none";
    column.insertBefore(mount, region[0]);

    /* The first page (Academia) is a route of the STATE like every
     * other: its title comes from its state entry, never from whatever
     * the document happens to say — so nothing can confuse it. */
    var homeTitle = (byId[POLICY.homeId] && byId[POLICY.homeId].title) || document.title;
    var current = POLICY.homeId;

    /* WhatsApp strategy: while the visitor is on any route other than
     * home, a page reload (or tab close) raises the browser's own
     * "Reload site? Changes you made may not be saved" warning. On home
     * there is no warning. A confirmed reload lands back on home, which
     * is this page's initial render. Internal route clicks use the
     * History API and never trigger the warning. In the local
     * desktop shell the guard never arms: the native child webview
     * paints above the page, so the dialog would open behind it
     * and Ctrl+R would look frozen. External hosts keep it. */
    function guardUnload(event) {
      event.preventDefault();
      event.returnValue = "";
    }
    function syncUnloadGuard() {
      var localShell = POLICY.localShellHosts.indexOf(window.location.hostname) !== -1;
      if (localShell || current === POLICY.homeId) window.removeEventListener("beforeunload", guardUnload);
      else window.addEventListener("beforeunload", guardUnload);
    }
    /* History entries merge with whatever the account layer keeps in
     * the same state object (its eliteAccountView key), never wiping it. */
    function pushRoute(id) {
      var st = {};
      try { st = Object.assign({}, history.state || {}); } catch (e) {}
      st[POLICY.historyKeys.route] = id;
      history.pushState(st, "", POLICY.rootPath);
    }
    /* Login and sign-up live in the account layer (window.EliteAccountSPA,
     * the page's own overlay system) and are routes of this SPA too: when
     * its overlay is on screen, the current route IS the account view —
     * the unload guard arms, and this router leaves the screen to it. */
    var ACCOUNT_CLASS = POLICY.accountClass;
    function accountView() {
      if (!document.body.classList.contains(ACCOUNT_CLASS)) return null;
      return window[POLICY.accountGlobal] ? window[POLICY.accountGlobal].getView() : null;
    }
    if (window.MutationObserver) {
      new MutationObserver(function () {
        var v = accountView();
        if (POLICY.accountViews.indexOf(v) !== -1) current = v;
        else if (POLICY.accountViews.indexOf(current) !== -1) current = POLICY.homeId;
        syncUnloadGuard();
        wireAccountShadow();
      }).observe(document.body, { attributes: true, attributeFilter: ["class"] });
    }

    /* Zero URL display in the account areas (Kaua's rule, the same one
     * the route items follow): the avatar menu's Entrar/Cadastrar-se
     * entries and every anchor inside the account views lose their href,
     * so the browser status bar shows nothing on hover. The clicks are
     * served here through the account layer's own public API
     * (window.EliteAccountSPA); the sign-up type options pass the chosen
     * type through the history state (never through the URL — no
     * parameter may ever appear, not even briefly) and the account
     * controller reads it from there. The drag notice pill stays visible
     * above the account overlay on desktop: the overlay's shell style
     * hides every body child except its host, so the pill is exempted,
     * with the site's own desktop breakpoint (1024px). */
    var accountStyle = document.createElement("style");
    accountStyle.id = POLICY.accountCssId;
    accountStyle.textContent = "@media (min-width:" + POLICY.dragNotice.breakpointPx + "px){body." + ACCOUNT_CLASS + " > " + POLICY.dragNotice.selector + "{display:block !important;z-index:" + POLICY.dragNotice.zIndex + " !important}}";
    document.head.appendChild(accountStyle);

    function setSignupTipo(tipo) {
      var st = {};
      try { st = Object.assign({}, history.state || {}); } catch (e) {}
      if (tipo) st[POLICY.historyKeys.signupTipo] = tipo;
      else delete st[POLICY.historyKeys.signupTipo];
      history.replaceState(st, "", POLICY.rootPath);
    }
    function openAccountView(view) {
      if (view === POLICY.signupView) setSignupTipo(null);
      if (window[POLICY.accountGlobal]) {
        if (view === POLICY.loginView) window[POLICY.accountGlobal].openLogin();
        else if (view === POLICY.signupView) window[POLICY.accountGlobal].openSignup();
        else if (view === POLICY.homeId) window[POLICY.accountGlobal].backHome();
      } else if (POLICY.accountViews.indexOf(view) !== -1) location.assign(POLICY.accountFallbackPaths[view]);
      else location.assign(POLICY.rootPath);
    }
    function tagAccountAnchor(a) {
      var href = a.getAttribute("href");
      if (!href) return;
      var url;
      try { url = new URL(href, location.href); } catch (e) { return; }
      if (url.origin !== location.origin) return;
      var view = null;
      var tipo = null;
      if (POLICY.accountPaths.login.indexOf(url.pathname) !== -1) view = POLICY.loginView;
      else if (POLICY.accountPaths.signup.indexOf(url.pathname) !== -1) {
        var t = url.searchParams.get(POLICY.signupTipoParam);
        if (POLICY.signupTipos.indexOf(t) !== -1) tipo = t;
        else view = POLICY.signupView;
      } else if (POLICY.accountPaths.home.indexOf(url.pathname) !== -1 || href === POLICY.homeHash) view = POLICY.homeId;
      if (!view && !tipo) return;
      if (tipo) a.setAttribute(POLICY.dataAttributes.accountTipo, tipo);
      else a.setAttribute(POLICY.dataAttributes.accountView, view);
      if (!a.hasAttribute(POLICY.tabIndexAttribute)) a.setAttribute(POLICY.tabIndexAttribute, POLICY.tabIndexValue);
      a.removeAttribute("href");
      fixCursor(a);
    }
    function tagAccountAnchors(root, menusOnly) {
      var scopes = menusOnly ? root.querySelectorAll(POLICY.selectors.accountMenus) : [root];
      scopes.forEach(function (scope) {
        scope.querySelectorAll(POLICY.selectors.anchorsWithHref).forEach(tagAccountAnchor);
      });
      /* Anchors that arrive already tagged (the login page's own markup
       * carries the sign-up type options without href) only need the
       * hand cursor kept. */
      root.querySelectorAll(POLICY.selectors.accountTagged).forEach(fixCursor);
    }
    function accountTagged(node) {
      return node && node.closest ? node.closest(POLICY.selectors.accountTagged) : null;
    }
    function activateAccountTagged(el, event) {
      event.preventDefault();
      event.stopPropagation();
      var tipo = el.getAttribute(POLICY.dataAttributes.accountTipo);
      if (tipo) {
        setSignupTipo(tipo);
        if (window[POLICY.accountGlobal]) window[POLICY.accountGlobal].openSignup();
        else location.assign(POLICY.rootPath);
        return;
      }
      openAccountView(el.getAttribute(POLICY.dataAttributes.accountView));
    }
    var shadowWired = false;
    function wireAccountShadow() {
      if (shadowWired) return;
      var host = document.getElementById(POLICY.accountHostId);
      if (!host || !host.shadowRoot) return;
      shadowWired = true;
      var sr = host.shadowRoot;
      tagAccountAnchors(sr, false);
      new MutationObserver(function () { tagAccountAnchors(sr, false); }).observe(sr, { childList: true, subtree: true });
      sr.addEventListener("click", function (event) {
        var el = accountTagged(event.target);
        if (el) activateAccountTagged(el, event);
      }, true);
      sr.addEventListener("keydown", function (event) {
        if (POLICY.activationKeys.indexOf(event.key) === -1) return;
        var el = accountTagged(event.target);
        if (el) activateAccountTagged(el, event);
      }, true);
    }
    if (window.MutationObserver) {
      tagAccountAnchors(document, true);
      new MutationObserver(function () { tagAccountAnchors(document, true); }).observe(document.body, { childList: true, subtree: true });
    }

    /* Every clickable item shows the hand cursor, like a real link does
     * (Kaua's rule): an anchor without href loses the browser's default
     * pointer, and a few of the site's own classes never defined one
     * (measured: 4 of the 156 route items computed to cursor:auto — the
     * navigation-menu_menuSubLink cards). Wherever the computed cursor
     * is not already the hand, it is set inline, only on items this
     * router manages. */
    function fixCursor(el) {
      try {
        if (window.getComputedStyle(el).cursor !== POLICY.pointerCursor) el.style.cursor = POLICY.pointerCursor;
      } catch (e) {}
    }
    /* Route items are not links (no href at all), exactly like WhatsApp's
     * clickable rows: the browser status bar shows nothing on hover;
     * here we keep keyboard focus where none existed, plus the hand
     * cursor above. */
    document.querySelectorAll(POLICY.selectors.routeTarget).forEach(function (link) {
      if (!link.hasAttribute(POLICY.tabIndexAttribute)) link.setAttribute(POLICY.tabIndexAttribute, POLICY.tabIndexValue);
      fixCursor(link);
    });
    document.querySelectorAll(POLICY.selectors.navTrigger).forEach(function (t) {
      fixCursor(t);
    });
    document.addEventListener("keydown", function (event) {
      if (POLICY.activationKeys.indexOf(event.key) === -1) return;
      var node = event.target;
      var tagged = accountTagged(node);
      if (tagged) { activateAccountTagged(tagged, event); return; }
      var link = node && node.closest ? node.closest(POLICY.selectors.routeTarget) : null;
      if (!link) return;
      event.preventDefault();
      link.click();
    }, true);

    /* Routes may declare their content as a fragment file (contentUrl)
     * plus extra stylesheets (css): both load lazily on first visit and
     * are cached on the route object, the same fetch-a-fragment pattern
     * the bundle's docs SPA uses for its pages. */
    var cssLoaded = {};
    var cssReady = {};
    function ensureRouteCss(route) {
      var pendentes = [];
      (route.css || []).forEach(function (href) {
        if (!cssLoaded[href]) {
          var link = document.createElement("link");
          link.rel = "stylesheet";
          link.href = href;
          cssLoaded[href] = link;
          cssReady[href] = new Promise(function (resolve) {
            link.onload = resolve;
            link.onerror = resolve;
          });
          document.head.appendChild(link);
        }
        pendentes.push(cssReady[href]);
      });
      return Promise.all(pendentes);
    }
    /* A route's extra stylesheets belong to that route alone: leaving
     * the route removes them, so they can never restyle the home page
     * (header, footer, brand) after a visit to the content page. */
    function releaseRouteCss(route) {
      var keep = route.css || [];
      Object.keys(cssLoaded).forEach(function (href) {
        if (keep.indexOf(href) !== -1) return;
        cssLoaded[href].remove();
        delete cssLoaded[href];
        delete cssReady[href];
      });
    }
    /* A route with extra stylesheets confines them to the mount through
     * the .elite-pricing-scope class (the sheets are @scope-wrapped), so
     * they can never restyle the app header/footer. The mount mirrors
     * the page theme classes so the scoped sheets' .dark/.light-theme
     * variable rules resolve exactly as on the page itself. */
    /* The header item of the page being viewed is marked with
     * aria-current="page": the design's own sliding-highlight manager
     * treats that as its resting target, so the item keeps the full
     * original hover look (the sliding gray pill resting under it and
     * the gray-1000 text) for as long as its route is the active one.
     * The pin below writes the same state the manager writes on hover,
     * so the pill is already in place when the route opens; the manager
     * takes over from there (hover moves it, leaving returns it here). */
    function syncNavActive() {
      if (!headerWrap) return;
      headerWrap.querySelectorAll(POLICY.selectors.routeTarget).forEach(function (a) {
        var r = byPath[a.getAttribute(POLICY.dataAttributes.target)];
        var on = !!r && r.id === current && current !== POLICY.homeId;
        if (on) a.setAttribute(POLICY.ariaCurrentAttribute, POLICY.ariaCurrentValue);
        else a.removeAttribute(POLICY.ariaCurrentAttribute);
        a.style.removeProperty("color");
        a.style.removeProperty("background");
      });
      pinHighlight();
    }

    /* Writes the resting highlight state for whichever header item is
     * marked aria-current="page" right now — the same state the design's
     * sliding-highlight manager writes. Used after route renders and,
     * for full-page destinations, the instant the item is clicked, so
     * the active page shows as active before the browser leaves. */
    function pinHighlight() {
      if (!headerWrap) return;
      var ul = headerWrap.querySelector(POLICY.selectors.highlightNav);
      if (!ul) return;
      var active = ul.querySelector(POLICY.selectors.highlightActive);
      ul.querySelectorAll(POLICY.selectors.highlightMarked).forEach(function (el) {
        if (el !== active) el.removeAttribute(POLICY.highlightActiveAttribute);
      });
      if (!active) { ul.setAttribute(POLICY.highlightVisibleAttribute, POLICY.highlightHiddenValue); return; }
      var cr = ul.getBoundingClientRect();
      var tr = active.getBoundingClientRect();
      if (!tr.width) { ul.setAttribute(POLICY.highlightVisibleAttribute, POLICY.highlightHiddenValue); return; }
      ul.style.setProperty(POLICY.highlightVars.x, (tr.left - cr.left + ul.scrollLeft).toFixed(2) + "px");
      ul.style.setProperty(POLICY.highlightVars.y, (tr.top - cr.top + ul.scrollTop).toFixed(2) + "px");
      ul.style.setProperty(POLICY.highlightVars.width, tr.width.toFixed(2) + "px");
      ul.style.setProperty(POLICY.highlightVars.height, tr.height.toFixed(2) + "px");
      ul.setAttribute(POLICY.highlightVisibleAttribute, POLICY.highlightVisibleValue);
      active.setAttribute(POLICY.highlightActiveAttribute, POLICY.highlightVisibleValue);
    }

    function syncScopeTheme() {
      if (!POLICY.scopeClasses.some(function (c) { return mount.classList.contains(c); })) return;
      var html = document.documentElement;
      POLICY.themeClasses.forEach(function (c) {
        mount.classList.toggle(c, html.classList.contains(c));
      });
    }
    if (window.MutationObserver) {
      new MutationObserver(syncScopeTheme).observe(document.documentElement, { attributes: true, attributeFilter: ["class"] });
    }

    function fetchRouteContent(route) {
      if (route.content || !route.contentUrl) return Promise.resolve();
      if (route._fetchPromise) return route._fetchPromise;
      route._fetchPromise = (window[POLICY.backoffGlobal] ? window[POLICY.backoffGlobal](route.contentUrl) : fetch(route.contentUrl)).then(function (res) { return res.text(); }).then(function (html) {
        route.content = html;
        delete route._fetchPromise;
      }).catch(function () { delete route._fetchPromise; });
      return route._fetchPromise;
    }

    /* Atomic navigation: a content route is entered only when ALL of
     * it is ready — fragment fetched and stylesheets applied — so the
     * visitor never sees the shell (header/footer) waiting on an empty
     * or unstyled middle. Until then, the current page stays exactly
     * as it is. Preparing the stylesheets while another page is shown
     * is safe: they are @scope-confined to the route's mount and style
     * nothing outside it. */
    /* Prepared pages (Pricing, Sales) are complete documents, prepared
     * on the server. Following the WhatsApp pattern they open as
     * windows INSIDE this shell: the address stays on the root, the
     * shell's chrome gives way, and the prepared document lives in a
     * frame that was warmed up while the visitor was on home — so the
     * click lands on a page that is already loaded, never on a wait. */
    var frameHost = null;
    var frames = {};
    function ensureFrameHost() {
      if (frameHost && frameHost.isConnected) return frameHost;
      if (!frameHost) {
        frameHost = document.createElement("div");
        frameHost.id = POLICY.frameHostId;
        frameHost.style.cssText = POLICY.frameHostCss;
      }
      document.body.appendChild(frameHost);
      return frameHost;
    }
    function ensureFrame(route) {
      /* Mission Control is a top-level page, never an iframe clone: its
       * embedded browser is a child webview of the exe, positioned from
       * the top document, so a hidden frame copy can only paint black. */
      if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) return null;
      ensureFrameHost();
      if (frames[route.id]) return frames[route.id];
      var f = document.createElement("iframe");
      f.src = route.fullPage;
      f.title = route.title;
      f.style.cssText = POLICY.frameCss;
      frameHost.appendChild(f);
      frames[route.id] = f;
      return f;
    }

    /* Repasse do tema as janelas preparadas (correcao 2026-11-14): a
     * janela nasce com o tema gravado no momento em que carregou, e a
     * troca feita na casca nao chega sozinha a um frame oculto — o
     * relato do Kaua e duas verificacoes mostraram as janelas paradas
     * no tema do nascimento. Como toda exibicao (e cada reafirmacao do
     * assentamento) passa por applyFrame, e aqui que a casca entrega o
     * tema atual a janela, chamando a propria ressincronizacao dela. */
    function syncFrameTheme(f) {
      try {
        var w = f && f.contentWindow;
        if (!w) return;
        if (typeof w[POLICY.theme.resyncGlobal] === "function") { w[POLICY.theme.resyncGlobal](); return; }
        var saved = null;
        try { saved = window.localStorage.getItem(POLICY.theme.storageKey); } catch (_) {}
        if (saved && typeof w[POLICY.theme.setterGlobal] === "function") w[POLICY.theme.setterGlobal](saved, false);
      } catch (_) {}
    }
    function applyFrame(route) {
      var host = ensureFrameHost();
      host.style.background = document.documentElement.style.backgroundColor || POLICY.frameFallbackBackground;
      var f = ensureFrame(route);
      syncFrameTheme(f);
      Object.keys(frames).forEach(function (k) {
        var want = frames[k] === f ? "block" : "none";
        if (frames[k].style.display !== want) frames[k].style.display = want;
      });
      if (host.style.display !== "block") host.style.display = "block";
      chrome.forEach(function (el) { if (el.style.display !== "none") el.style.display = "none"; });
      region.forEach(function (el) { if (el.style.display !== "none") el.style.display = "none"; });
      if (mount.style.display !== "none") mount.style.display = "none";
    }
    /* Self-healing view guard: while a prepared window is the current
     * route, any outside code that re-shows the shell's regions, hides
     * the window or detaches its host is corrected on the spot — style
     * and child-list mutations are watched directly, so no timer (and
     * no timer throttling) is involved. applyFrame writes only on
     * difference, so the guard cannot loop on its own corrections. */
    var viewGuard = null;
    function armViewGuard() {
      if (viewGuard || !window.MutationObserver) return;
      viewGuard = new MutationObserver(function () {
        var r = byId[current];
        if (r && r.fullPage) applyFrame(r);
      });
      chrome.concat(region, [mount]).forEach(function (el) {
        viewGuard.observe(el, { attributes: true, attributeFilter: ["style"] });
      });
      viewGuard.observe(document.body, { childList: true });
    }
    /* The shell's own bundle finishes starting up AFTER this router and
     * re-asserts the home regions it owns; a window opened by an early
     * click (before the page settles) could be painted over by that
     * startup pass. Until the page has settled, the window's state is
     * re-asserted a few times — idempotently, and only while its route
     * is still the current one. */
    function settleFrame() {
      POLICY.settleFrameMs.forEach(function (ms) {
        setTimeout(function () {
          var r = byId[current];
          if (r && r.fullPage) applyFrame(r);
        }, ms);
      });
      if (document.readyState !== "complete") {
        window.addEventListener("load", function () {
          var r = byId[current];
          if (r && r.fullPage) applyFrame(r);
        });
      }
    }
    function openFrame(route) {
      current = route.id;
      applyFrame(route);
      document.title = route.title;
      syncNavActive();
      syncUnloadGuard();
      settleFrame();
      armViewGuard();
    }
    function closeFrame() {
      if (!frameHost) return;
      frameHost.style.display = "none";
      Object.keys(frames).forEach(function (k) { frames[k].style.display = "none"; });
    }
    /* Warm the prepared windows while the visitor is on home (the
     * Vercel prefetch idea): by the time a window is clicked, its
     * document has long finished loading inside the hidden frame. */
    var warmed = false;
    function warmFrames() {
      /* Top-level only: a warmed full-page shell must not warm its
       * own copies again, or every frame multiplies the next level. */
      if (window.top !== window.self) return;
      if (warmed) return;
      warmed = true;
      state.routes.forEach(function (route) { if (route.fullPage) ensureFrame(route); });
    }

    var navSeq = 0;
    function go(id) {
      var route = byId[id] || byId[POLICY.homeId];
      if (route.fullPage) { render(route.id); return; }
      if (!route.contentUrl) { render(route.id); return; }
      var seq = ++navSeq;
      Promise.all([fetchRouteContent(route), ensureRouteCss(route)]).then(function () {
        var st = {};
        try { st = history.state || {}; } catch (e) {}
        if (seq === navSeq && st[POLICY.historyKeys.route] === route.id) render(route.id);
      });
    }

    function render(id) {
      var route = byId[id] || byId[POLICY.homeId];
      if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) { location.assign(route.fullPage); return; }
      if (route.fullPage) { openFrame(route); return; }
      closeFrame();
      if (route.contentUrl && !route.content) { go(route.id); return; }
      current = route.id;
      releaseRouteCss(route);
      if (route.content === POLICY.accountContent) { syncUnloadGuard(); return; }
      if (route.id === POLICY.homeId) {
        POLICY.scopeClasses.forEach(function (c) { mount.classList.remove(c); });
        chrome.forEach(function (el) { el.style.display = ""; });
        region.forEach(function (el) { el.style.display = ""; });
        mount.style.display = "none";
        mount.style.visibility = "";
        mount.innerHTML = "";
        document.title = homeTitle;
        /* Home owns no header item: the resting pill hides (the design's
         * own rule when nothing is current) instead of staying lit on
         * the last visited route. */
        if (headerWrap) headerWrap.querySelectorAll(POLICY.selectors.currentRouteTarget).forEach(function (el) { el.removeAttribute(POLICY.ariaCurrentAttribute); });
      } else {
        POLICY.scopeClasses.forEach(function (c) { mount.classList.remove(c); });
        if (route.scope) mount.classList.add(route.scope);
        syncScopeTheme();
        region.forEach(function (el) { el.style.display = "none"; });
        mount.innerHTML = route.content || "";
        (route.js || []).forEach(function (srcJs) {
          var iniciar = function () {
            var f = window[POLICY.routeInitGlobal] && window[POLICY.routeInitGlobal][route.id];
            if (f) f(mount);
          };
          if (window[POLICY.routeInitGlobal] && window[POLICY.routeInitGlobal][route.id]) { iniciar(); return; }
          if (!document.querySelector('script[' + POLICY.dataAttributes.routeJs + '="' + srcJs + '"]')) {
            var s = document.createElement("script");
            s.src = srcJs;
            s.setAttribute(POLICY.dataAttributes.routeJs, srcJs);
            s.onload = iniciar;
            document.head.appendChild(s);
          }
        });
        mount.style.display = "";
        if (route.css && route.css.length) {
          mount.style.visibility = "hidden";
          ensureRouteCss(route).then(function () {
            if (current === route.id) mount.style.visibility = "";
          });
        } else {
          mount.style.visibility = "";
        }
        chrome.forEach(function (el) { el.style.display = route.content ? "" : "none"; });
        document.title = route.title;
      }
      syncNavActive();
      syncUnloadGuard();
      window.scrollTo(0, 0);
    }

    document.addEventListener("click", function (event) {
      if (event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
      var node = event.target;
      var tagged = accountTagged(node);
      if (tagged) { activateAccountTagged(tagged, event); return; }
      var link = node && node.closest ? node.closest(POLICY.selectors.routeTarget) : null;
      if (!link) return;
      var route = byPath[link.getAttribute(POLICY.dataAttributes.target)];
      if (!route) return;
      event.preventDefault();
      if (route.fullPage) {
        var ul0 = headerWrap ? headerWrap.querySelector(POLICY.selectors.highlightNav) : null;
        if (ul0) {
          var alvo = link.getAttribute(POLICY.dataAttributes.target);
          ul0.querySelectorAll(POLICY.selectors.routeTarget).forEach(function (a) {
            if (a.getAttribute(POLICY.dataAttributes.target) === alvo) a.setAttribute(POLICY.ariaCurrentAttribute, POLICY.ariaCurrentValue);
            else a.removeAttribute(POLICY.ariaCurrentAttribute);
          });
          pinHighlight();
        }
        if (route.id !== current) { pushRoute(route.id); go(route.id); }
        return;
      }
      if (route.id === current) return;
      pushRoute(route.id);
      go(route.id);
    }, true);

    window.addEventListener("popstate", function (event) {
      var st = event.state || {};
      if (POLICY.accountViews.indexOf(st[POLICY.historyKeys.accountView]) !== -1) {
        current = st[POLICY.historyKeys.accountView];
        syncUnloadGuard();
        return;
      }
      go(st[POLICY.historyKeys.route] ? st[POLICY.historyKeys.route] : POLICY.homeId);
    });

    /* A fresh load never restores the account view (Kaua's coherence
     * rule): reloading while on login or sign-up lands on home, exactly
     * like every other route. The account layer restores its view from
     * this same state object on DOMContentLoaded, and this router runs
     * before that, so the mark is scrubbed here first. The one planned
     * exception is the hand-off from the standalone login page, whose
     * sign-up type options pass the chosen type through sessionStorage
     * (never through the URL) and land here to open the sign-up view. */
    var bootState = {};
    try { bootState = Object.assign({}, history.state || {}); } catch (e) {}
    if (POLICY.accountViews.indexOf(bootState[POLICY.historyKeys.accountView]) !== -1) {
      delete bootState[POLICY.historyKeys.accountView];
      delete bootState[POLICY.historyKeys.signupTipo];
    }
    bootState[POLICY.historyKeys.route] = POLICY.homeId;
    history.replaceState(bootState, "", POLICY.rootPath);
    var handoffTipo = null;
    try {
      handoffTipo = sessionStorage.getItem(POLICY.storage.signupTipoKey);
      if (handoffTipo) sessionStorage.removeItem(POLICY.storage.signupTipoKey);
    } catch (e) {}
    /* Warm-up: while the home idles, the fragments of the content
     * routes are fetched into the route cache and their stylesheets
     * are preloaded (never applied here: applying them stays render's
     * job, route by route), so the first visit renders instantly and
     * complete instead of streaming in. */
    function warmRoutes() {
      if (window.top !== window.self) return;
      state.routes.forEach(function (route) {
        if (!route.contentUrl || route.content || route.fullPage) return;
        (route.css || []).forEach(function (href) {
          var pre = document.createElement("link");
          pre.rel = "preload";
          pre.as = "style";
          pre.href = href;
          document.head.appendChild(pre);
        });
        fetchRouteContent(route);
      });
    }
    if (window.requestIdleCallback) requestIdleCallback(warmRoutes, { timeout: POLICY.warmRoutesIdleTimeoutMs });
    else setTimeout(warmRoutes, POLICY.warmRoutesFallbackMs);
    /* Warm early, not only at idle: on a cold profile (a private tab,
     * a first visit) the first click can land before any idle warm-up
     * ran — by then the window must already be loading. A pointer over
     * a window's item starts that window at once (the intent signal). */
    if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", function () { setTimeout(warmFrames, POLICY.warmFramesDelayMs); });
    else setTimeout(warmFrames, POLICY.warmFramesDelayMs);
    if (window.requestIdleCallback) requestIdleCallback(warmFrames, { timeout: POLICY.warmFramesIdleTimeoutMs });
    else setTimeout(warmFrames, POLICY.warmFramesFallbackMs);
    document.addEventListener("pointerover", function (event) {
      if (window.top !== window.self) return;
      var a = event.target && event.target.closest ? event.target.closest(POLICY.selectors.routeTarget) : null;
      if (!a) return;
      var r = byPath[a.getAttribute(POLICY.dataAttributes.target)];
      if (r && r.fullPage) ensureFrame(r);
    }, true);

    /* The windows bridge: a prepared page living in a frame cannot
     * navigate the shell itself, so its route clicks arrive here as
     * messages and are served by this same router — another prepared
     * window swaps in, a shell route closes the window and renders, and
     * the address never leaves the root. The frame also reports its own
     * location when it moves on its own (Back/Forward inside it), and
     * the shell's notion of the current route follows. */
    var FRAME_PATHS = POLICY.framePaths;
    window.addEventListener("message", function (event) {
      if (event.origin !== window.location.origin) return;
      var d = event.data || {};
      if (d.type === POLICY.messageTypes.nav) {
        var route = byPath[d.target];
        if (!route) return;
        if (route.id === current) return;
        pushRoute(route.id);
        go(route.id);
      } else if (d.type === POLICY.messageTypes.framePath) {
        var rid = FRAME_PATHS[d.path];
        /* A window's location report only syncs while a window route is
         * the current one (Back/Forward inside the open window). The
         * warmed windows also report as they load — those reports must
         * never pull the shell off the route it is on, least of all off
         * the first page: the home state is the anchor and its title is
         * its own. */
        if (rid && byId[rid] && byId[rid].fullPage && rid !== current &&
            byId[current] && byId[current].fullPage) {
          current = rid;
          document.title = byId[rid].title;
          syncUnloadGuard();
        }
      }
    });

    /* The head boot script may have captured a window click that landed
     * before this router finished loading; it is executed now, as the
     * visitor's first navigation. From here on the boot listener steps
     * aside (the ready flag) and this router owns the clicks. */
    window[POLICY.routerReadyGlobal] = true;
    var earlyNav = window[POLICY.earlyNavGlobal] || [];
    if (earlyNav.length) {
      var er = byPath[earlyNav[earlyNav.length - 1]];
      if (er && er.fullPage && er.id !== current) { pushRoute(er.id); go(er.id); }
    }

    if (POLICY.signupTipos.indexOf(handoffTipo) !== -1) {
      setSignupTipo(handoffTipo);
      if (window[POLICY.accountGlobal]) window[POLICY.accountGlobal].openSignup();
    }
  })();
  """

  # The actuator source above keeps its comments; the served script
  # drops comment blocks and blank lines at compile time. The actuator
  # contains no comment markers inside string literals, so this is a
  # plain text transform, verified against the original router.
  @served_actuator @actuator
                   |> String.replace(~r{/\*.*?\*/}s, "")
                   |> String.split("\n")
                   |> Enum.reject(&(String.trim(&1) == ""))
                   |> Enum.join("\n")

  @js "window.ELITE_SPA_POLICY=" <> Jason.encode!(@policy) <> ";\n" <> @served_actuator
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  @doc "The navigation decisions as Elixir data."
  def policy, do: @policy

  @doc "The generated JavaScript: policy assignment plus the actuator."
  def js, do: @js

  @doc "The generated JavaScript as a base64 data URI, ready to serve."
  def data_uri, do: @data_uri
end
