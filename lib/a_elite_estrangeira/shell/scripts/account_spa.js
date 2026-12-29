try{
(function () {
  "use strict";
  function start() {
  var HOST_ID = "account-spa-host";
  var STATE_KEY = "accountView";
  var CLASS = "account-spa-active";
  var VIEWS = { login: "/login.html", signup: "/signup.html" };
  var current = "home";
  var cache = new Map();
  var generation = 0;
  var homeScroll = 0;
  var homeTitle = document.title;
  var host = null;
  var shadow = null;
  var previousFocus = null;
  var hiddenChildren = [];
  var accountScriptPromise = null;
  var media = window.matchMedia ? window.matchMedia("(prefers-color-scheme: dark)") : null;

  function preference() {
    try {
      var saved = localStorage.getItem("zeit-theme") || localStorage.getItem("site-theme") || localStorage.getItem("elite-academy-theme");
      return ["light", "dark", "system"].includes(saved) ? saved : "dark";
    } catch (error) {
      return "dark";
    }
  }

  function theme() {
    var value = preference();
    if (value === "system") return media && media.matches ? "dark" : "light";
    return value;
  }

  function syncTheme() {
    if (host) host.setAttribute("data-theme", theme());
  }

  function mainElement() {
    return document.querySelector("main");
  }

  function ensureHost() {
    var main = mainElement();
    if (host) {
      if (main && host.parentElement !== main) main.appendChild(host);
      return;
    }
    var existing = document.getElementById(HOST_ID);
    if (existing && existing.shadowRoot) {
      host = existing;
      shadow = existing.shadowRoot;
    } else {
      host = document.createElement("section");
      host.id = HOST_ID;
      host.setAttribute("aria-label", "Acesso à A Elite Estrangeira");
      host.setAttribute("data-theme", theme());
      host.style.cssText = "display:none;width:100%;position:relative;contain:layout style;";
      (main || document.body).appendChild(host);
      shadow = host.attachShadow({ mode: "open" });
    }
    shadow.addEventListener("click", function (event) {
      var target = event.target;
      var tipo = target && target.closest ? target.closest("[data-account-tipo]") : null;
      if (tipo) {
        event.preventDefault();
        openSignup(tipo.getAttribute("data-account-tipo"));
        return;
      }
      var anchor = target && target.closest ? target.closest("a[href]") : null;
      if (!anchor) return;
      var href = anchor.getAttribute("href");
      if (href === "/login" || href === "/login.html") {
        event.preventDefault();
        transition("login", true);
      } else if (href === "/signup" || href === "/signup.html") {
        event.preventDefault();
        transition("signup", true);
      } else if (href === "/" || href === "#home") {
        event.preventDefault();
        transition("home", true);
      }
    });
    shadow.addEventListener("keydown", function (event) {
      if (event.key !== "Enter" && event.key !== " ") return;
      var target = event.target;
      var tipo = target && target.closest ? target.closest("[data-account-tipo]") : null;
      if (!tipo) return;
      event.preventDefault();
      openSignup(tipo.getAttribute("data-account-tipo"));
    });
  }

  function scopedCss(css) {
    return css
      .replace(/html\[data-theme="dark"\]/g, ':host([data-theme="dark"])')
      .replace(/html\s*,\s*body\s*\{/g, ":host{")
      .replace(/(^|[\s}])body\s*\{/g, "$1:host{")
      .replace(/:root/g, ":host") +
      ".page{min-height:0;padding:48px 0}" +
      "@media(max-width:680px){.frame{min-height:0}.page{padding:24px 0}}";
  }

  function loadScript(src) {
    return new Promise(function (resolve, reject) {
      var existing = document.querySelector('script[src="' + src + '"]');
      if (existing) {
        resolve();
        return;
      }
      var script = document.createElement("script");
      script.src = src;
      script.defer = true;
      script.onload = resolve;
      script.onerror = reject;
      document.head.appendChild(script);
    });
  }

  function ensureAccountScript() {
    if (window.Account) return Promise.resolve();
    if (!accountScriptPromise) {
      accountScriptPromise = loadScript("/src/js/content_copy_guard.js")
        .then(function () { return loadScript("/src/js/account.js"); })
        .then(function () {
          if (!window.Account) throw new Error("Account controller unavailable");
        })
        .catch(function (error) {
          accountScriptPromise = null;
          throw error;
        });
    }
    return accountScriptPromise;
  }

  function ensureRoboto() {
    if (document.querySelector('link[href="/src/css/roboto-local.css"]')) return;
    var link = document.createElement("link");
    link.rel = "stylesheet";
    link.href = "/src/css/roboto-local.css";
    document.head.appendChild(link);
  }

  async function load(view) {
    if (cache.has(view)) return cache.get(view);
    var responses = await Promise.all([
      fetch(VIEWS[view], { credentials: "same-origin", cache: "no-store", headers: { Accept: "text/html" } }),
      fetch("/src/css/account.css", { credentials: "same-origin", cache: "no-store", headers: { Accept: "text/css" } })
    ]);
    if (!responses[0].ok || !responses[1].ok) throw new Error("Account template unavailable");
    var doc = new DOMParser().parseFromString(await responses[0].text(), "text/html");
    var page = doc.querySelector(".page");
    if (!page || !doc.querySelector(".brand-icon")) throw new Error("Account template unavailable");
    var template = {
      markup: page.outerHTML,
      css: scopedCss(await responses[1].text()),
      title: doc.title
    };
    cache.set(view, template);
    return template;
  }

  function placeholder(message, view) {
    ensureHost();
    shadow.replaceChildren();
    var element = document.createElement("div");
    element.setAttribute("role", "status");
    element.style.cssText = "min-height:420px;display:flex;align-items:center;justify-content:center;background:#000;color:#fff;font:15px Roboto,Arial,sans-serif;padding:24px;text-align:center";
    element.textContent = message;
    if (view) {
      var link = document.createElement("a");
      link.href = "/" + view;
      link.textContent = view === "login" ? "Entrar" : "Cadastrar-se";
      link.style.cssText = "color:#a8c7fa;margin-left:8px";
      element.appendChild(link);
    }
    shadow.appendChild(element);
  }

  function render(template, view) {
    ensureHost();
    ensureRoboto();
    var parsed = new DOMParser().parseFromString(template.markup, "text/html");
    var element = parsed.querySelector(".page");
    if (!element) throw new Error("Account template unavailable");
    var page = document.importNode(element, true);
    shadow.replaceChildren(page);
    if (window.CSSStyleSheet && shadow.adoptedStyleSheets) {
      var sheet = new CSSStyleSheet();
      sheet.replaceSync(template.css);
      shadow.adoptedStyleSheets = [sheet];
    } else {
      var link = document.createElement("link");
      link.rel = "stylesheet";
      link.href = "/src/css/account.css";
      shadow.prepend(link);
    }
    window.Account.mount(page);
    host.dataset.view = view;
    document.title = template.title || "A Elite Estrangeira";
    syncTheme();
    var heading = shadow.querySelector(".heading");
    if (heading) heading.focus({ preventScroll: true });
  }

  function hideHome() {
    hiddenChildren = [];
    var container = mainElement() || document.body;
    Array.from(container.children).forEach(function (child) {
      if (child === host || child.id === "original-drag-notice") return;
      hiddenChildren.push([child, child.style.display]);
      child.style.display = "none";
    });
    var footer = document.querySelector("footer");
    var footerWrap = footer && footer.parentElement;
    if (footerWrap && !container.contains(footerWrap)) {
      hiddenChildren.push([footerWrap, footerWrap.style.display]);
      footerWrap.style.display = "none";
    }
  }

  function restoreHome() {
    hiddenChildren.forEach(function (entry) {
      entry[0].style.display = entry[1];
    });
    hiddenChildren = [];
  }

  async function open(view) {
    var id = ++generation;
    var wasActive = document.body.classList.contains(CLASS);
    if (!wasActive) {
      homeScroll = window.scrollY || 0;
      previousFocus = document.activeElement;
    }
    ensureHost();
    syncTheme();
    try {
      var declared = host.getAttribute("data-account-mount") === view &&
        shadow.querySelector(".page") && !host.dataset.mounted;
      if (declared) {
        await ensureAccountScript();
        if (id !== generation || current !== view) return;
        window.Account.mount(shadow.querySelector(".page"));
        host.dataset.mounted = "1";
        host.dataset.view = view;
        document.body.classList.add(CLASS);
        if (!wasActive) hideHome();
        host.style.display = "block";
        syncTheme();
        var declaredHeading = shadow.querySelector(".heading");
        if (declaredHeading) declaredHeading.focus({ preventScroll: true });
        return;
      }
      var template = await load(view);
      await ensureAccountScript();
      if (id !== generation || current !== view) return;
      document.body.classList.add(CLASS);
      if (!wasActive) hideHome();
      host.style.display = "block";
      syncTheme();
      window.scrollTo(0, 0);
      render(template, view);
      host.dataset.mounted = "1";
    } catch (error) {
      if (id !== generation) return;
      console.error("AccountSPA", error);
      document.body.classList.add(CLASS);
      if (!wasActive) hideHome();
      host.style.display = "block";
      placeholder("Não foi possível abrir a interface.", view);
    }
  }

  function close() {
    generation++;
    document.body.classList.remove(CLASS);
    restoreHome();
    if (host) {
      host.style.display = "none";
      host.dataset.view = "home";
    }
    document.title = homeTitle;
    window.scrollTo(0, homeScroll);
    if (previousFocus && previousFocus.isConnected) {
      try { previousFocus.focus({ preventScroll: true }); } catch (error) {}
    }
  }

  function transition(view, record, tipo) {
    if (view !== "home" && !Object.prototype.hasOwnProperty.call(VIEWS, view)) return;
    if (!document.body || (current === view && !tipo)) return;
    if (record) {
      var state = {};
      try { state = Object.assign({}, history.state || {}); } catch (error) {}
      state.route = "home";
      if (view === "home") {
        delete state[STATE_KEY];
        delete state.signupTipo;
      } else {
        state[STATE_KEY] = view;
        if (view === "signup" && tipo) state.signupTipo = tipo;
        if (view === "login") delete state.signupTipo;
      }
      history.pushState(state, "", location.origin + "/");
    }
    current = view;
    if (view === "home") close();
    else open(view);
  }

  function openSignup(tipo) {
    if (tipo && ["pessoal", "crianca", "empresa"].includes(tipo)) {
      transition("signup", true, tipo);
    } else {
      transition("signup", true);
    }
  }

  window.addEventListener("popstate", function (event) {
    var view = event.state && event.state[STATE_KEY];
    transition(view === "login" || view === "signup" ? view : "home", false);
  });
  window.addEventListener("storage", function (event) {
    if (!event.key || ["zeit-theme", "site-theme", "elite-academy-theme"].includes(event.key)) syncTheme();
  });
  if (media && media.addEventListener) media.addEventListener("change", syncTheme);
  if (window.MutationObserver) {
    new MutationObserver(syncTheme).observe(document.documentElement, {
      attributes: true,
      attributeFilter: ["class"]
    });
  }

  window.AccountSPA = {
    getView: function () { return current; },
    openLogin: function () { transition("login", true); },
    openSignup: function () { openSignup(); },
    backHome: function () { transition("home", true); },
    close: function () { transition("home", false); },
    restore: function (view) {
      if (view !== "login" && view !== "signup") return;
      transition("home", false);
      transition(view, false);
    }
  };

  function openDeclaredMount() {
    var mount = document.querySelector("[data-account-mount]");
    if (!mount) return;
    var view = mount.getAttribute("data-account-mount");
    if (view !== "login" && view !== "signup") return;
    var tipo = null;
    try { tipo = new URLSearchParams(location.search).get("tipo"); } catch (error) {}
    if (view === "signup" && tipo && ["pessoal", "crianca", "empresa"].includes(tipo)) {
      try {
        var state = Object.assign({}, history.state || {});
        state[STATE_KEY] = view;
        state.signupTipo = tipo;
        history.replaceState(state, "", location.href);
      } catch (error) {}
      transition(view, false, tipo);
    } else {
      transition(view, false);
    }
  }

  openDeclaredMount();
  if (!document.querySelector("[data-account-mount]")) {
    setTimeout(function () {
      load("login").catch(function () {});
      load("signup").catch(function () {});
      ensureAccountScript().catch(function () {});
    }, 800);
  }
  }
  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", start, { once: true });
  } else {
    start();
  }
})();
}catch(e){console.error('AccountSPA',e)}
