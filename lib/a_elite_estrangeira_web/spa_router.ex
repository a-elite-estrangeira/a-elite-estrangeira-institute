defmodule AEliteEstrangeiraWeb.SpaRouter do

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
    topLevelFullPages: ["/illuminati-dwb-monitoring", "/illuminati-mission-control", "/illuminati-career-control", "/illuminati-bhv-telegram", "/illuminati-whatsapp-leads"],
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
  (() => {
    "use strict";
    var POLICY = window.ELITE_SPA_POLICY; if (!POLICY) return; var state = window.ELITE_SPA_STATE;
    if (!state || !state.routes) return;
    if (document.getElementById(POLICY.internalMarkerId)) {
      var internalByPath = {};
      state.routes.forEach(function (route) { internalByPath[route.path] = route; });
      internalByPath[POLICY.homeAliasPath] = state.routes.filter(function (route) { return route.id === POLICY.homeId; })[0];
      document.addEventListener("click", function (event) {
        if (event.button !== 0 || event.ctrlKey || event.metaKey || event.shiftKey || event.altKey) return;
        var node = event.target;
        var link = node && node.closest ? node.closest(POLICY.selectors.routeTarget) : null;
        if (!link) return;
        var route = internalByPath[link.getAttribute(POLICY.dataAttributes.target)];
        if (!route) return;
        if (POLICY.topLevelFullPages.indexOf(route.fullPage) !== -1) {
          event.preventDefault();
          if (route.fullPage !== window.location.pathname) location.assign(route.fullPage);
        } else if (route.id === POLICY.homeId) {
          event.preventDefault();
          location.assign(POLICY.rootPath);
        }
      }, true);
      return;
    }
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

    var homeTitle = (byId[POLICY.homeId] && byId[POLICY.homeId].title) || document.title;
    var bootRoute = null;
    if (POLICY.topLevelFullPages.indexOf(window.location.pathname) !== -1) {
      state.routes.forEach(function (route) { if (route.fullPage === window.location.pathname) bootRoute = route; });
    }
    var current = bootRoute ? bootRoute.id : POLICY.homeId;

    function guardUnload(event) {
      event.preventDefault();
      event.returnValue = "";
    }
    function syncUnloadGuard() {
      var localShell = POLICY.localShellHosts.indexOf(window.location.hostname) !== -1;
      if (localShell || current === POLICY.homeId) window.removeEventListener("beforeunload", guardUnload);
      else window.addEventListener("beforeunload", guardUnload);
    }
    function pushRoute(id) {
      var st = {};
      try { st = Object.assign({}, history.state || {}); } catch (e) {}
      st[POLICY.historyKeys.route] = id;
      history.pushState(st, "", POLICY.rootPath);
    }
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

    function fixCursor(el) {
      try {
        if (window.getComputedStyle(el).cursor !== POLICY.pointerCursor) el.style.cursor = POLICY.pointerCursor;
      } catch (e) {}
    }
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
    function releaseRouteCss(route) {
      var keep = route.css || [];
      Object.keys(cssLoaded).forEach(function (href) {
        if (keep.indexOf(href) !== -1) return;
        cssLoaded[href].remove();
        delete cssLoaded[href];
        delete cssReady[href];
      });
    }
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
    var warmed = false;
    function warmFrames() {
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

    var bootState = {};
    try { bootState = Object.assign({}, history.state || {}); } catch (e) {}
    if (POLICY.accountViews.indexOf(bootState[POLICY.historyKeys.accountView]) !== -1) {
      delete bootState[POLICY.historyKeys.accountView];
      delete bootState[POLICY.historyKeys.signupTipo];
    }
    if (bootRoute) {
      bootState[POLICY.historyKeys.route] = bootRoute.id;
      history.replaceState(bootState, "", window.location.pathname);
      syncNavActive();
      syncUnloadGuard();
    } else {
      bootState[POLICY.historyKeys.route] = POLICY.homeId;
      history.replaceState(bootState, "", POLICY.rootPath);
    }
    var handoffTipo = null;
    try {
      handoffTipo = sessionStorage.getItem(POLICY.storage.signupTipoKey);
      if (handoffTipo) sessionStorage.removeItem(POLICY.storage.signupTipoKey);
    } catch (e) {}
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
        if (rid && byId[rid] && byId[rid].fullPage && rid !== current &&
            byId[current] && byId[current].fullPage) {
          current = rid;
          document.title = byId[rid].title;
          syncUnloadGuard();
        }
      }
    });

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

  @served_actuator @actuator
                   |> String.replace(~r{/\*.*?\*/}s, "")
                   |> String.split("\n")
                   |> Enum.reject(&(String.trim(&1) == ""))
                   |> Enum.join("\n")

  @js "window.ELITE_SPA_POLICY=" <> Jason.encode!(@policy) <> ";\n" <> @served_actuator
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  def policy, do: @policy

  def js, do: @js

  def data_uri, do: @data_uri
end
