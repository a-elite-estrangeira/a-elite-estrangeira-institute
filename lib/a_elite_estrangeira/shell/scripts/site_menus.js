document.addEventListener('DOMContentLoaded',function(){
try{
(function () {
  var rootSelector = ".navigation-menu_root__HT1ea";
  var triggerSelector = ".navigation-menu_trigger__AmZ48";
  var viewportPositionSelector = ".navigation-menu_viewportPosition__U0Mm6";
  var viewportClass = "navigation-menu_viewport__6i_54";
  var closeTimer = null;
  var defaultActiveTrigger = null;
  var headerScrollQueued = false;
  var lastHeaderElement = null;
  var lastHeaderScrolled = null;
  var overlayManager = window.UIOverlayManager;

  function getRoot() {
    return document.querySelector(rootSelector);
  }

  function getHeader() {
    return document.querySelector("[data-navigation-header]");
  }

  function getScrollTop() {
    return window.pageYOffset || document.documentElement.scrollTop || document.body.scrollTop || 0;
  }

  function getTriggers(root) {
    return Array.from(root.querySelectorAll(triggerSelector));
  }

  function getViewportPosition(root) {
    return root.querySelector(viewportPositionSelector);
  }

  function getContent(trigger) {
    var contentId = trigger.getAttribute("aria-controls");
    return contentId ? document.getElementById(contentId) : null;
  }

  function clearTimer() {
    if (closeTimer) {
      window.clearTimeout(closeTimer);
      closeTimer = null;
    }
  }

  function setTriggerState(root, activeTrigger, suppressDefault) {
    getTriggers(root).forEach(function (trigger) {
      var isOpen = trigger === activeTrigger;
      var isRestingActive = !activeTrigger && !suppressDefault && trigger === defaultActiveTrigger;

      trigger.setAttribute("data-state", isOpen ? "open" : "closed");
      trigger.setAttribute("data-active", isOpen || isRestingActive ? "open" : "closed");
      trigger.setAttribute("aria-expanded", isOpen ? "true" : "false");
    });
  }

  function setSourceContentState(root, activeContent) {
    getTriggers(root).forEach(function (trigger) {
      var content = getContent(trigger);
      var isActive = content === activeContent;

      if (!content) {
        return;
      }

      content.setAttribute("data-state", isActive ? "open" : "closed");
      content.setAttribute("aria-hidden", isActive ? "false" : "true");
      content.style.pointerEvents = "none";
    });
  }

  function makeContentInteractive(content) {
    content.setAttribute("data-state", "open");
    content.setAttribute("aria-hidden", "false");
    content.style.pointerEvents = "auto";
    content.querySelectorAll('[tabindex="-1"]').forEach(function (element) {
      element.removeAttribute("tabindex");
    });
  }

  function closeMenu(root, suppressDefault) {
    var viewportPosition;

    if (!root) {
      return false;
    }

    viewportPosition = getViewportPosition(root);
    clearTimer();
    setTriggerState(root, null, Boolean(suppressDefault));
    setSourceContentState(root, null);

    if (viewportPosition) {
      viewportPosition.innerHTML = "";
    }

    return true;
  }

  function dismissContextMenusForHeader(reason) {
    overlayManager.closeGroup("context-menu", {
      reason: reason || "header-hover",
      restoreFocus: false,
    });
  }

  function activateStandaloneLink(root) {
    dismissContextMenusForHeader("standalone-header-link");
    overlayManager.closeGroup("header", {
      reason: "standalone-header-link",
      suppressDefault: true,
    });
    closeMenu(root, true);
  }

  function updateHeaderScrollState() {
    var header = getHeader();
    var hasScrolled = getScrollTop() > 0;

    if (!header) {
      lastHeaderElement = null;
      lastHeaderScrolled = null;
      return;
    }

    if (header === lastHeaderElement && hasScrolled === lastHeaderScrolled) {
      return;
    }
    lastHeaderElement = header;
    lastHeaderScrolled = hasScrolled;

    header.classList.toggle("hasScrolled", hasScrolled);
    header.setAttribute("data-scrolled", hasScrolled ? "true" : "false");

    if (hasScrolled) {
      header.setAttribute("data-expand", "false");
    } else {
      header.removeAttribute("data-expand");
    }
  }

  function scheduleHeaderScrollUpdate() {
    if (headerScrollQueued) return;
    headerScrollQueued = true;
    window.requestAnimationFrame(function () {
      headerScrollQueued = false;
      updateHeaderScrollState();
    });
  }

  function scheduleClose() {
    clearTimer();
    closeTimer = window.setTimeout(function () {
      overlayManager.close("desktop-navigation", { source: "hover-leave" });
    }, 120);
  }

  function openMenu(root, trigger) {
    var viewportPosition;
    var sourceContent;

    if (!root || !trigger) {
      return false;
    }

    viewportPosition = getViewportPosition(root);
    sourceContent = getContent(trigger);
    var viewport =
      viewportPosition && viewportPosition.querySelector("." + viewportClass);
    var content = sourceContent && sourceContent.cloneNode(true);

    if (!viewportPosition || !sourceContent || !content) {
      return false;
    }

    clearTimer();
    setTriggerState(root, trigger);
    setSourceContentState(root, sourceContent);
    makeContentInteractive(content);

    if (!viewport) {
      viewport = document.createElement("div");
      viewport.setAttribute("data-state", "open");
      viewport.setAttribute("data-orientation", "horizontal");
      viewport.className = viewportClass;
      viewport.style.setProperty("--radix-navigation-menu-viewport-width", "760px");
      viewport.style.setProperty("--radix-navigation-menu-viewport-height", "356px");

      viewport.addEventListener("mouseenter", clearTimer);
      viewport.addEventListener("mouseleave", function () {
        scheduleClose();
      });

      viewportPosition.appendChild(viewport);
    }

    viewport.replaceChildren(content);
    viewport.style.setProperty(
      "--radix-navigation-menu-viewport-width",
      Math.max(320, content.scrollWidth) + "px"
    );
    viewport.style.setProperty(
      "--radix-navigation-menu-viewport-height",
      Math.max(120, content.scrollHeight) + "px"
    );
    return true;
  }

  overlayManager.register("desktop-navigation", {
    group: "header",
    blocksScroll: false,
    dismissOnEscape: true,
    closeGroupsOnOpen: ["context-menu"],
    open: function (payload) {
      return openMenu(getRoot(), payload && payload.trigger);
    },
    close: function (payload) {
      return closeMenu(getRoot(), payload && payload.suppressDefault);
    },
  });

  function init() {
    var root = getRoot();

    updateHeaderScrollState();
    window.addEventListener("scroll", function () {
      scheduleHeaderScrollUpdate();
      }, { passive: true });
    window.addEventListener("resize", scheduleHeaderScrollUpdate);

    if (!root) {
      return;
    }

    defaultActiveTrigger =
      getTriggers(root).find(function (trigger) {
        return trigger.getAttribute("data-active") === "open";
      }) || null;

    setTriggerState(root, null);

    getTriggers(root).forEach(function (trigger) {
      trigger.addEventListener("mouseenter", function () {
        dismissContextMenusForHeader("header-trigger-hover");
        overlayManager.open("desktop-navigation", { source: "hover", trigger: trigger });
      });
      trigger.addEventListener("focus", function () {
        dismissContextMenusForHeader("header-trigger-focus");
        overlayManager.open("desktop-navigation", { source: "focus", trigger: trigger });
      });
      trigger.addEventListener("mouseleave", function () {
        scheduleClose();
      });
    });

    Array.from(
      root.querySelectorAll(
        ".navigation-menu_list__1vwjh > li > .navigation-menu_link__vSiGj"
      )
    ).forEach(function (link) {
      link.addEventListener("mouseenter", function () {
        activateStandaloneLink(root);
      });
      link.addEventListener("focus", function () {
        activateStandaloneLink(root);
      });
      link.addEventListener("mouseleave", function () {
        scheduleClose();
      });
      link.addEventListener("blur", function () {
        scheduleClose();
      });
    });

    root.addEventListener("mouseenter", clearTimer);
    root.addEventListener("mouseleave", function () {
      scheduleClose();
    });
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();

(function () {
  var rootSelector = "#mobile-menu-toggle";
  var buttonSelector = ".toggle_mobileMenuToggle__W5y02";
  var menuId = "mobile-menu-content";
  var overlayManager = window.UIOverlayManager;

  function icon(name) {
    var paths = {
      home: '<path fill-rule="evenodd" clip-rule="evenodd" d="M8 1L0 15H16L8 1ZM8 4.02335L2.58477 13.5H13.4152L8 4.02335Z" fill="currentColor"></path>',
      system: '<path fill-rule="evenodd" clip-rule="evenodd" d="M1 3.25C1 1.45507 2.45507 0 4.25 0H11.75C13.5449 0 15 1.45507 15 3.25V15.25V16H14.25H1.75H1V15.25V3.25ZM4.25 1.5C3.2835 1.5 2.5 2.2835 2.5 3.25V14.5H13.5V3.25C13.5 2.2835 12.7165 1.5 11.75 1.5H4.25ZM4 4C4 3.44772 4.44772 3 5 3H11C11.5523 3 12 3.44772 12 4V10H4V4ZM9 13H12V11.5H9V13Z" fill="currentColor"></path>',
      light: '<path fill-rule="evenodd" clip-rule="evenodd" d="M8.75 0.75V0H7.25V0.75V2V2.75H8.75V2V0.75ZM11.182 3.75732L11.7123 3.22699L12.0659 2.87344L12.5962 2.34311L13.6569 3.40377L13.1265 3.9341L12.773 4.28765L12.2426 4.81798L11.182 3.75732ZM8 10.5C9.38071 10.5 10.5 9.38071 10.5 8C10.5 6.61929 9.38071 5.5 8 5.5C6.61929 5.5 5.5 6.61929 5.5 8C5.5 9.38071 6.61929 10.5 8 10.5ZM8 12C10.2091 12 12 10.2091 12 8C12 5.79086 10.2091 4 8 4C5.79086 4 4 5.79086 4 8C4 10.2091 5.79086 12 8 12ZM13.25 7.25H14H15.25H16V8.75H15.25H14H13.25V7.25ZM0.75 7.25H0V8.75H0.75H2H2.75V7.25H2H0.75ZM2.87348 12.0659L2.34315 12.5962L3.40381 13.6569L3.93414 13.1265L4.28769 12.773L4.81802 12.2426L3.75736 11.182L3.22703 11.7123L2.87348 12.0659ZM3.75735 4.81798L3.22702 4.28765L2.87347 3.9341L2.34314 3.40377L3.4038 2.34311L3.93413 2.87344L4.28768 3.22699L4.81802 3.75732L3.75735 4.81798ZM12.0659 13.1265L12.5962 13.6569L13.6569 12.5962L13.1265 12.0659L12.773 11.7123L12.2426 11.182L11.182 12.2426L11.7123 12.773L12.0659 13.1265ZM8.75 13.25V14V15.25V16H7.25V15.25V14V13.25H8.75Z" fill="currentColor"></path>',
      dark: '<path fill-rule="evenodd" clip-rule="evenodd" d="M1.5 8.00005C1.5 5.53089 2.99198 3.40932 5.12349 2.48889C4.88136 3.19858 4.75 3.95936 4.75 4.7501C4.75 8.61609 7.88401 11.7501 11.75 11.7501C11.8995 11.7501 12.048 11.7454 12.1953 11.7361C11.0955 13.1164 9.40047 14.0001 7.5 14.0001C4.18629 14.0001 1.5 11.3138 1.5 8.00005ZM6.41706 0.577759C2.78784 1.1031 0 4.22536 0 8.00005C0 12.1422 3.35786 15.5001 7.5 15.5001C10.5798 15.5001 13.2244 13.6438 14.3792 10.9921L13.4588 9.9797C12.9218 10.155 12.3478 10.2501 11.75 10.2501C8.71243 10.2501 6.25 7.78767 6.25 4.7501C6.25 3.63431 6.58146 2.59823 7.15111 1.73217L6.41706 0.577759ZM13.25 1V1.75V2.75L14.25 2.75H15V4.25H14.25H13.25V5.25V6H11.75V5.25V4.25H10.75L10 4.25V2.75H10.75L11.75 2.75V1.75V1H13.25Z" fill="currentColor"></path>',
    };

    return '<svg data-testid="geist-icon" height="16" stroke-linejoin="round" viewBox="0 0 16 16" width="16" style="color: currentcolor;">' + paths[name] + "</svg>";
  }

  function getButton() {
    var root = document.querySelector(rootSelector);
    return root && root.querySelector(buttonSelector);
  }

  function closestWithClassText(element, text) {
    var current = element;

    while (current && current !== document.body) {
      if (typeof current.className === "string" && current.className.indexOf(text) !== -1) {
        return current;
      }

      current = current.parentElement;
    }

    return null;
  }

  function getHeaderTargets() {
    var logoNavigation = document.querySelector(".header_header__z_e5g > .flex.items-center.gap-8");
    var mobileSearchLauncher = document.querySelector(".header_right__RkxkJ .cmdklaunch_wrapper__JQ6t7");
    var mobileSearch = mobileSearchLauncher && closestWithClassText(mobileSearchLauncher, "min-[1150px]:hidden");

    return [logoNavigation, mobileSearch].filter(Boolean);
  }

  function hideHeaderTargets() {
    getHeaderTargets().forEach(function (element) {
      if (!element.hasAttribute("data-mobile-menu-original-visibility")) {
        element.setAttribute("data-mobile-menu-original-visibility", element.style.visibility || "");
      }

      element.style.visibility = "hidden";
    });
  }

  function restoreHeaderTargets() {
    document.querySelectorAll("[data-mobile-menu-original-visibility]").forEach(function (element) {
      element.style.visibility = element.getAttribute("data-mobile-menu-original-visibility");
      element.removeAttribute("data-mobile-menu-original-visibility");
    });
  }

  function setMobileMenuOpen(isOpen) {
    document.documentElement.toggleAttribute("data-mobile-menu-open", isOpen);
    document.body.toggleAttribute("data-mobile-menu-open", isOpen);
  }

  function getSelectedTheme() {
    try {
      return localStorage.getItem("zeit-theme") || (localStorage.getItem("site-theme") || localStorage.getItem("elite-academy-theme")) || "dark";
    } catch (error) {
      return "dark";
    }
  }

  function setTheme(theme) {
    if (typeof window.setSiteTheme === "function") {
      window.setSiteTheme(theme, true);
      return;
    }

    var resolvedTheme =
      theme === "system"
        ? (window.matchMedia("(prefers-color-scheme: light)").matches ? "light" : "dark")
        : theme;

    document.documentElement.classList.remove("light-theme", "dark-theme", "light", "dark");
    document.documentElement.classList.add(resolvedTheme === "light" ? "light-theme" : "dark-theme");
    document.documentElement.classList.add(resolvedTheme);
    document.documentElement.style.colorScheme = resolvedTheme;
    try {
      localStorage.setItem("zeit-theme", theme);
    } catch (error) {}
  }

  function closeMenu() {
    var menu = document.getElementById(menuId);
    var closeButton = document.querySelector('[data-mobile-header-menu-close="true"]');
    var button = getButton();

    if (button) {
      button.setAttribute("data-expanded", "false");
      button.setAttribute("aria-expanded", "false");
      button.setAttribute("aria-label", "Abrir menu");
    }

    setMobileMenuOpen(false);
    restoreHeaderTargets();

    if (menu) {
      menu.remove();
    }

    if (closeButton) {
      closeButton.remove();
    }

    return true;
  }

  function createCloseButton(anchorRect) {
    var closeButton = document.createElement("button");

    closeButton.type = "button";
    closeButton.setAttribute("data-mobile-header-menu-close", "true");
    closeButton.setAttribute("aria-label", "Close menu");
    closeButton.setAttribute("data-geist-button", "");
    closeButton.setAttribute("data-prefix", "false");
    closeButton.setAttribute("data-suffix", "false");
    closeButton.setAttribute("data-version", "v1");
    closeButton.className =
      "outline-none m-0 border-0 align-baseline no-underline group/trigger relative cursor-pointer select-none flex items-center justify-center rounded-full";
    closeButton.style.setProperty("--geist-icon-size", "16px");

    if (anchorRect) {
      var closeButtonSize = 32;
      var left = Math.max(0, Math.min(anchorRect.left, window.innerWidth - closeButtonSize));
      var top = Math.max(0, anchorRect.top);

      closeButton.style.setProperty("top", Math.round(top) + "px", "important");
      closeButton.style.setProperty("right", "auto", "important");
      closeButton.style.setProperty("left", Math.round(left) + "px", "important");
    }

    closeButton.innerHTML =
      '<span data-mobile-header-menu-close-icon class="shrink-0 flex items-center justify-center">' +
      '<svg data-testid="geist-icon" height="16" stroke-linejoin="round" style="color: currentcolor;" viewBox="0 0 16 16" width="16">' +
      '<path clip-rule="evenodd" d="M12.4697 13.5303L13 14.0607L14.0607 13L13.5303 12.4697L9.06065 7.99999L13.5303 3.53032L14.0607 2.99999L13 1.93933L12.4697 2.46966L7.99999 6.93933L3.53032 2.46966L2.99999 1.93933L1.93933 2.99999L2.46966 3.53032L6.93933 7.99999L2.46966 12.4697L1.93933 13L2.99999 14.0607L3.53032 13.5303L7.99999 9.06065L12.4697 13.5303Z" fill="currentColor" fill-rule="evenodd"></path>' +
      "</svg></span>";
    closeButton.addEventListener("click", function () {
      overlayManager.close("mobile-menu", { source: "close-button", restoreFocus: true });
    });

    return closeButton;
  }

  function openMenu() {
    var button = getButton();
    var buttonRect = button && button.getBoundingClientRect();
    var menu = document.createElement("div");

    closeMenu();

    if (button) {
      button.setAttribute("data-expanded", "true");
      button.setAttribute("aria-expanded", "true");
      button.setAttribute("aria-label", "Fechar menu");
    }

    menu.id = menuId;
    menu.className = "popover_scrollWrapper__HNGBM";
    menu.style.setProperty("--background-color", "var(--ds-background-100)");
    menu.innerHTML =
      '<nav class="popover_wrapper__Rxdol">' +
      '<section><ul>' +
      '<li><a href="/docs" data-zone="667155" class="link_link__hbWKh no-underline popover_navigationListItemLink__mO5gr" data-prefetch="true">Documentação</a></li>' +
      '</ul></section>' +
      '<section><ul>' +
      '<li class="popover_themeSwitcher__HWbbC"><p>Tema</p><fieldset class="tailwind theme-switcher_root__DrzBE popover_themeSwitcherComponent__KfdcZ"><legend class="sr-only">Selecione um tema de exibição:</legend>' +
      '<span style="height: 100%;"><input aria-label="sistema" type="radio" value="system" id="theme-switch-system-mobile"><label for="theme-switch-system-mobile"><span class="sr-only">sistema</span>' + icon("system") + "</label></span>" +
      '<span style="height: 100%;"><input aria-label="claro" type="radio" value="light" id="theme-switch-light-mobile"><label for="theme-switch-light-mobile"><span class="sr-only">claro</span>' + icon("light") + "</label></span>" +
      '<span style="height: 100%;"><input aria-label="escuro" type="radio" value="dark" id="theme-switch-dark-mobile"><label for="theme-switch-dark-mobile"><span class="sr-only">escuro</span>' + icon("dark") + "</label></span>" +
      "</fieldset></li>" +
      "</ul></section></nav>";

    menu.addEventListener("change", function (event) {
      if (event.target.matches('input[name="mobile-theme"], input[type="radio"][value]')) {
        var value = event.target.value;
        setTheme(value);
      }
    });

    var selectedTheme = getSelectedTheme();

    menu.querySelectorAll('input[type="radio"]').forEach(function (input) {
      input.setAttribute("name", "mobile-theme");
      input.checked = input.value === selectedTheme;
    });

    document.body.appendChild(menu);
    var closeButton = createCloseButton(buttonRect);
    document.body.appendChild(closeButton);
    setMobileMenuOpen(true);
    hideHeaderTargets();
    closeButton.focus();
    return true;
  }

  function toggleMenu(event) {
    event.preventDefault();
    overlayManager.toggle("mobile-menu", { source: "launcher", opener: event.currentTarget || getButton() });
  }

  overlayManager.register("mobile-menu", {
    group: "modal",
    blocksScroll: true,
    dismissOnEscape: true,
    closeGroupsOnOpen: ["header"],
    open: openMenu,
    close: closeMenu,
  });

  function init() {
    try {
      var bootState = history.state || {};
      if (bootState.panelView && !currentPanelView) {
        history.replaceState(panelHistoryState(null), "", window.location.pathname);
      }
    } catch (error) {}
    var button = getButton();

    if (!button) {
      return;
    }

    button.addEventListener("click", toggleMenu);
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", init);
  } else {
    init();
  }
})();

(function () {
  "use strict";

  var buttonSelector = '[data-geist-menu-button][aria-label="Account options"]';
  var portalId = "profile-menu-portal";
  var menuId = "profile-menu";
  var currentSession = { authenticated: false, role: "guest", user: null, csrf: null };
  var overlayManager = window.UIOverlayManager;

  function getButton() {
    return document.querySelector(buttonSelector);
  }

  function escapeHtml(value) {
    return String(value == null ? "" : value)
      .replace(/&/g, "&amp;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;")
      .replace(/"/g, "&quot;")
      .replace(/'/g, "&#39;");
  }

  function closeMenu() {
    var portal = document.getElementById(portalId);
    var button = getButton();
    if (button) {
      button.setAttribute("aria-expanded", "false");
      button.removeAttribute("data-is-open");
    }
    if (portal) portal.remove();
    return true;
  }

  function createMenuLink(href, id, text, action) {
    var classes = "link_link__hbWKh no-underline outline-none cursor-pointer flex items-center px-2 h-10 rounded-[6px] text-[var(--ds-gray-1000)] w-full data-selected:bg-[var(--ds-gray-alpha-100)] data-highlighted:bg-[var(--ds-gray-alpha-100)] aria-disabled:cursor-default aria-disabled:text-[var(--ds-gray-700)] aria-disabled:pointer-none disabled:cursor-default disabled:text-[var(--ds-gray-700)] disabled:pointer-none max-sm:h-12 max-sm:text-base";
    var inner = '<span id="' + id + '">' + text + "</span>";
    if (action) {
      return (
        '<li data-geist-menu-item="" role="none">' +
        '<button type="button" aria-labelledby="' + id + '" data-geist-menu-item="" role="menuitem" tabindex="-1" data-zone="2d9dc9" class="' + classes + ' bg-transparent border-0 text-left" style="--geist-icon-size: 18px;" data-profile-action="' + action + '">' +
        inner +
        "</button></li>"
      );
    }
    return (
      '<li data-geist-menu-item="" data-geist-menu-link="" role="none">' +
      '<a href="' + href + '" aria-labelledby="' + id + '" data-geist-menu-item="" role="menuitem" tabindex="-1" data-zone="2d9dc9" class="' + classes + '" style="--geist-icon-size: 18px;" data-prefetch="true">' +
      inner +
      "</a></li>"
    );
  }

  function simpleMenuMarkup(button) {
    var items = "";
    if (currentSession.authenticated) {
      items += createMenuLink("#", "profile-menu-logout", "Sign out", "logout");
    } else {
      items += createMenuLink("/login", "profile-menu-login", "Sign in");
      items += createMenuLink("/signup", "profile-menu-signup", "Sign up");
    }
    items += createMenuLink("#", "profile-menu-admin", "Admin", "admin");
    items += createMenuLink("#", "profile-menu-exterior", "Exterior", "exterior");
    items += createMenuLink("#", "profile-menu-client", "Client", "client");
    return '<ul aria-labelledby="' + button.id + '" id="' + menuId + '" class="data-[state=\'closed\']:animate-fade-popover-out m-0 text-sm p-2 overscroll-contain shadow-[var(--ds-shadow-menu)] rounded-[12px] outline-none bg-[var(--ds-background-100)] overflow-x-hidden overflow-y-auto [-webkit-overflow-scrolling:_touch] max-sm:rounded-b-none max-sm:![width:_unset]" data-geist-menu="" data-version="v1" role="menu" tabindex="-1" style="width: 190px;">' + items + "</ul>";
  }

  function rolesMarkup(payload) {
    if (!payload || !Array.isArray(payload.roles)) {
      return '<p class="m-0 px-2 py-2 text-sm text-gray-900">Roles unavailable.</p>';
    }
    return payload.roles.map(function (role) {
      var current = payload.current_role === role.id ? " (current)" : "";
      var capabilities = Array.isArray(role.capabilities) && role.capabilities.length
        ? '<p class="m-0 text-[13px] text-gray-900">' + escapeHtml(role.capabilities.join(", ")) + '</p>'
        : "";
      return '<div class="px-2 py-1.5" data-admin-role="' + escapeHtml(role.id) + '">' +
        '<p class="m-0 text-sm font-medium !text-gray-1000">' + escapeHtml(role.label) + current + '</p>' +
        '<p class="m-0 text-[13px] text-gray-900">' + escapeHtml(role.mandate) + '</p>' + capabilities + '</div>';
    }).join("");
  }

  function selectMenuItem(menu, item) {
    Array.from(menu.querySelectorAll("[role='menuitem']")).forEach(function (menuItem) {
      if (menuItem === item) menuItem.setAttribute("data-selected", "");
      else menuItem.removeAttribute("data-selected");
    });
  }

  function bindMenuHover(menu) {
    var items = Array.from(menu.querySelectorAll("[role='menuitem']"));
    if (items[0]) selectMenuItem(menu, items[0]);
    items.forEach(function (item) {
      item.addEventListener("mouseenter", function () { selectMenuItem(menu, item); });
    });
  }

  function fetchSession() {
    return fetch("/auth/session", { headers: { accept: "application/json" }, credentials: "same-origin", cache: "no-store" })
      .then(function (response) { return response.ok ? response.json() : null; })
      .then(function (payload) {
        if (payload) {
          currentSession = {
            authenticated: payload.authenticated === true,
            role: payload.role || (payload.authenticated ? "client" : "guest"),
            user: payload.account || null,
            csrf: payload.csrf || null
          };
        }
        return payload;
      })
      .catch(function () { return null; });
  }

  function signOut() {
    return fetchSession().then(function () {
      return fetch("/auth/logout", {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "content-type": "application/json", "x-csrf-token": currentSession.csrf || "" },
        body: "{}"
      });
    }).then(function () {
      currentSession = { authenticated: false, role: "guest", user: null, csrf: null };
      window.location.href = "/";
    }).catch(function () {
      window.location.href = "/";
    });
  }

  function bindMenuActions(menu) {
    var logout = menu.querySelector('[data-profile-action="logout"]');
    if (logout) {
      logout.addEventListener("click", function (event) {
        event.preventDefault();
        signOut();
      });
    }
    [["admin", function () { return openPanelPage("admin"); }], ["exterior", function () { return openPanelPage("exterior"); }], ["client", function () { return openPanelPage("client"); }]].forEach(function (pair) {
      var item = menu.querySelector('[data-profile-action="' + pair[0] + '"]');
      if (item) {
        item.addEventListener("click", function (event) {
          event.preventDefault();
          pair[1]();
        });
      }
    });
  }

  function fetchAdminRoles() {
    return fetch("/api/v1/admin-roles", { headers: { accept: "application/json" }, credentials: "same-origin", cache: "no-store" })
      .then(function (response) { return response.ok ? response.json() : null; })
      .catch(function () { return null; });
  }

  var savedMainNodes = null;
  var savedMainTitle = null;
  var currentPanelView = null;
  var panelNavSeq = 0;
  var PANEL_VIEWS = ["admin", "exterior", "client"];

  function panelHistoryState(view) {
    var state = {};
    try { state = Object.assign({}, history.state || {}); } catch (error) {}
    if (view) state.panelView = view;
    else delete state.panelView;
    delete state.accountView;
    delete state.signupTipo;
    state.route = "home";
    return state;
  }

  function pushPanelHistory(view) {
    var state = {};
    try { state = history.state || {}; } catch (error) {}
    if (state.panelView === view && currentPanelView === view) return;
    history.pushState(panelHistoryState(view), "", window.location.pathname);
  }

  function panelItemMarkup(item) {
    var title = escapeHtml(item.title || "");
    var description = item.description ? '<p class="m-0 mt-1 text-sm text-gray-900">' + escapeHtml(item.description) + '</p>' : "";
    var status = item.status ? '<p class="m-0 mt-2 text-[12px] text-gray-900">' + escapeHtml(item.status) + '</p>' : "";
    var inner = '<p class="m-0 text-base font-medium !text-gray-1000">' + title + '</p>' + description + status;
    var style = 'display:block;padding:16px;border:1px solid var(--ds-gray-400);border-radius:12px;text-decoration:none;color:inherit;background:transparent;text-align:left;width:100%';
    if (item.action === "recovery_code") {
      return '<div data-panel-item="' + escapeHtml(item.id || "") + '" style="' + style + '">' + inner +
        '<form data-recovery-code-form style="display:flex;gap:8px;flex-wrap:wrap;margin-top:12px">' +
        '<input name="identifier" type="email" autocomplete="email" placeholder="Account e-mail" aria-label="Account e-mail" style="flex:1 1 220px;min-height:36px;padding:0 12px;border-radius:8px;border:1px solid var(--ds-gray-400);background:transparent;color:inherit">' +
        '<button type="submit" style="min-height:36px;padding:0 16px;border-radius:999px;border:1px solid var(--ds-gray-400);background:transparent;color:inherit;cursor:pointer">Issue code</button>' +
        '</form><p class="m-0 mt-2 text-sm text-gray-900" data-recovery-code-result role="status"></p></div>';
    }
    if (item.action) {
      return '<button type="button" data-panel-item="' + escapeHtml(item.id || "") + '" data-panel-action="' + escapeHtml(item.action) + '" style="' + style + ';cursor:pointer">' + inner + '</button>';
    }
    if (typeof item.href === "string" && item.href.charAt(0) === "/") {
      return '<a data-panel-item="' + escapeHtml(item.id || "") + '" href="' + escapeHtml(item.href) + '" style="' + style + '">' + inner + '</a>';
    }
    return '<div data-panel-item="' + escapeHtml(item.id || "") + '" style="' + style + '">' + inner + '</div>';
  }

  function panelSectionsMarkup(panel) {
    if (!panel || !Array.isArray(panel.sections)) return "";
    return panel.sections.map(function (section) {
      var items = Array.isArray(section.items) ? section.items.map(panelItemMarkup).join("") : "";
      return '<section data-panel-section="' + escapeHtml(section.id || "") + '" style="margin-top:28px">' +
        '<h2 class="m-0 text-lg font-medium !text-gray-1000">' + escapeHtml(section.title || "") + '</h2>' +
        '<div style="display:grid;grid-template-columns:repeat(auto-fit,minmax(240px,1fr));gap:12px;margin-top:12px">' + items + '</div></section>';
    }).join("");
  }

  function panelPageMarkup(view, payload) {
    var back = '<button type="button" class="cursor-pointer bg-transparent border-0 p-0 text-sm text-gray-900 hover:text-gray-1000" data-panel-page-back>Back</button>';
    var authorized = Boolean(payload) && payload.can_view_admin_panel === true &&
      Array.isArray(payload.roles) && payload.roles.length > 0;
    var panel = payload && payload.panels ? payload.panels[view] : null;
    if (view === "admin" && !authorized) {
      return '<section data-panel-page="denied" class="px-6 py-10">' + back +
        '<h1 tabindex="-1" class="m-0 mt-4 text-2xl font-medium !text-gray-1000">Admin</h1>' +
        '<p class="m-0 mt-2 text-sm text-gray-900">Not available from outside the installation.</p></section>';
    }
    if (!panel) {
      return '<section data-panel-page="denied" class="px-6 py-10">' + back +
        '<h1 tabindex="-1" class="m-0 mt-4 text-2xl font-medium !text-gray-1000">' + escapeHtml(view) + '</h1>' +
        '<p class="m-0 mt-2 text-sm text-gray-900">Panel unavailable.</p></section>';
    }
    return '<section data-panel-page="' + escapeHtml(view) + '" class="px-6 py-10">' + back +
      '<h1 tabindex="-1" class="m-0 mt-4 text-2xl font-medium !text-gray-1000">' + escapeHtml(panel.title || view) + '</h1>' +
      '<p class="m-0 mt-2 mb-4 text-sm text-gray-900">' + escapeHtml(panel.note || "") + '</p>' +
      (view === "admin" ? rolesMarkup(payload) : "") +
      panelSectionsMarkup(panel) + '</section>';
  }

  function restoreMain() {
    var main = document.querySelector("main");
    currentPanelView = null;
    if (!main || !savedMainNodes) return false;
    main.innerHTML = "";
    main.appendChild(savedMainNodes);
    savedMainNodes = null;
    main.removeAttribute("data-panel-page");
    if (savedMainTitle) document.title = savedMainTitle;
    savedMainTitle = null;
    return true;
  }

  function goBackFromPanel() {
    var state = {};
    try { state = history.state || {}; } catch (error) {}
    if (state.panelView && state.panelView === currentPanelView) {
      history.back();
      return;
    }
    panelNavSeq++;
    restoreMain();
  }

  function issueRecoveryCode(form) {
    var result = form.parentElement.querySelector("[data-recovery-code-result]");
    var identifier = form.querySelector('[name="identifier"]').value.trim();
    var button = form.querySelector('[type="submit"]');
    button.disabled = true;
    if (result) result.textContent = "";
    return fetchSession().then(function () {
      return fetch("/auth/recovery-codes", {
        method: "POST",
        credentials: "same-origin",
        cache: "no-store",
        headers: { "content-type": "application/json", "x-csrf-token": currentSession.csrf || "" },
        body: JSON.stringify({ identifier: identifier })
      });
    }).then(function (response) {
      return response.json().then(function (payload) {
        if (!response.ok) throw new Error(payload.message || "Recovery code unavailable.");
        return payload;
      });
    }).then(function (payload) {
      if (result) result.textContent = "Recovery code: " + payload.code + " · expires " + payload.expires_at;
      form.reset();
    }).catch(function (error) {
      if (result) result.textContent = error.message;
    }).finally(function () {
      button.disabled = false;
    });
  }

  function bindPanelActions(main) {
    var back = main.querySelector("[data-panel-page-back]");
    if (back) back.addEventListener("click", goBackFromPanel);
    main.querySelectorAll("[data-panel-action]").forEach(function (item) {
      item.addEventListener("click", function () {
        var action = item.getAttribute("data-panel-action");
        if (action === "client") openPanelPage("client");
        if (action === "sign_out") signOut();
      });
    });
    var recoveryForm = main.querySelector("[data-recovery-code-form]");
    if (recoveryForm) {
      recoveryForm.addEventListener("submit", function (event) {
        event.preventDefault();
        issueRecoveryCode(recoveryForm);
      });
    }
  }

  function swapMain(view, payload) {
    var main = document.querySelector("main");
    if (!main) return false;
    if (!savedMainNodes) {
      savedMainTitle = document.title;
      savedMainNodes = document.createDocumentFragment();
      while (main.firstChild) savedMainNodes.appendChild(main.firstChild);
    }
    currentPanelView = view;
    main.innerHTML = panelPageMarkup(view, payload);
    main.setAttribute("data-panel-page", view);
    var panel = payload && payload.panels ? payload.panels[view] : null;
    document.title = panel && panel.title ? panel.title : view;
    bindPanelActions(main);
    var heading = main.querySelector("[data-panel-page] h1");
    if (heading) heading.focus();
    window.scrollTo(0, 0);
    return true;
  }

  function openPanelPage(view, options) {
    if (PANEL_VIEWS.indexOf(view) === -1) return Promise.resolve(false);
    if (overlayManager && typeof overlayManager.close === "function") {
      overlayManager.close("profile", { source: "panel-page" });
    } else {
      closeMenu();
    }
    if (!options || options.record !== false) pushPanelHistory(view);
    if (document.body.classList.contains("account-spa-active") && window.AccountSPA) {
      window.AccountSPA.close();
    }
    var seq = ++panelNavSeq;
    return fetchAdminRoles().then(function (payload) {
      if (seq !== panelNavSeq) return false;
      return swapMain(view, payload);
    });
  }

  window.addEventListener("popstate", function (event) {
    var view = event.state && event.state.panelView;
    if (PANEL_VIEWS.indexOf(view) !== -1) {
      openPanelPage(view, { record: false });
      return;
    }
    panelNavSeq++;
    restoreMain();
    var accountView = event.state && event.state.accountView;
    if ((accountView === "login" || accountView === "signup") && window.AccountSPA) {
      setTimeout(function () { window.AccountSPA.restore(accountView); }, 0);
    }
  });

  function positionMenu(button, menuElement, width) {
    var rect = button.getBoundingClientRect();
    var menuWidth = width || 190;
    menuElement.style.position = "fixed";
    menuElement.style.top = Math.round(rect.bottom + 8) + "px";
    menuElement.style.left = Math.round(Math.max(8, rect.right - menuWidth)) + "px";
    menuElement.style.width = menuWidth + "px";
    menuElement.style.margin = "0";
    menuElement.style.transformOrigin = "top right";
  }

  function openSimpleMenu(button, portal) {
    var wrapper = document.createElement("div");
    wrapper.className = "z-[2001] [--border-color:var(--accents-2)]";
    wrapper.setAttribute("data-popper-reference-hidden", "false");
    wrapper.setAttribute("data-popper-escaped", "false");
    wrapper.setAttribute("data-popper-placement", "bottom-end");
    wrapper.innerHTML = simpleMenuMarkup(button);
    portal.appendChild(wrapper);
    positionMenu(button, wrapper, 190);
    var menu = wrapper.querySelector("ul");
    bindMenuHover(menu);
    bindMenuActions(menu);
    menu.focus();
    return true;
  }

  function openMenu() {
    var button = getButton();
    var portal = document.createElement("div");
    if (!button) return false;
    closeMenu();
    button.setAttribute("aria-expanded", "true");
    button.setAttribute("data-is-open", "true");
    portal.id = portalId;
    document.body.appendChild(portal);

    return openSimpleMenu(button, portal);
  }

  function toggleMenu(event) {
    var wasOpen = overlayManager.isActive("profile");

    event.preventDefault();
    event.stopPropagation();
    overlayManager.toggle("profile", { source: "launcher", opener: event.currentTarget || getButton() });

    if (wasOpen) return;

  }

  overlayManager.register("profile", {
    group: "header",
    blocksScroll: false,
    dismissOnEscape: true,
    dismissOnOutsidePointer: true,
    dismissOnScroll: true,
    dismissOnResize: true,
    closeGroupsOnOpen: ["context-menu"],
    getBoundary: function () {
      return document.getElementById(portalId);
    },
    getTrigger: getButton,
    open: openMenu,
    close: closeMenu,
  });

  function init() {
    var button = getButton();
    if (!button) return;
    fetchSession();
    button.addEventListener("click", toggleMenu);
  }

  if (document.readyState === "loading") document.addEventListener("DOMContentLoaded", init, { once: true });
  else init();
})();


}catch(e){console.error('SiteMenus',e)}
});
