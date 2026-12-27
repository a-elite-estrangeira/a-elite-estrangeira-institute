defmodule AEliteEstrangeiraWeb.SystemUtilitiesSpa do
  @moduledoc """
  System utilities SPA. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  15-system-utilities-spa.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 15-system-utilities-spa.js */
  (function () {
    "use strict";

    var utilityRoutes = new Set([
      "/docs/system-utilities/all-utilities",
      "/docs/system-utilities/password-tools",
      "/docs/system-utilities/system-tools",
      "/docs/system-utilities/browser-tools",
      "/docs/system-utilities/programmer-tools",
      "/docs/system-utilities/network-tools",
      "/docs/system-utilities/outlook-office",
      "/docs/system-utilities/64-bit-download",
      "/docs/system-utilities/panel",
      "/docs/system-utilities/forensics",
      "/docs/system-utilities/pre-release-tools",
    ]);
    var pageCache = new Map();
    var sequence = 0;

    function normalizePath(value) {
      var url = value instanceof URL ? value : new URL(value, location.href);
      var pathname = url.pathname.replace(/\/+$/, "");
      return pathname || "/";
    }

    function isUtilityRoute(value) {
      return utilityRoutes.has(normalizePath(value));
    }

    function getWrapper() {
      return document.querySelector(
        "main.layout-module__FPY_ma__main > .layout-module__FPY_ma__wrapper"
      );
    }

    function directRightParts(wrapper) {
      var children = Array.from(wrapper ? wrapper.children : []);
      return {
        content:
          children.find(function (child) {
            return child.classList.contains("content-module__6uRq_q__content");
          }) || null,
        toc:
          children.find(function (child) {
            return child.tagName === "ASIDE";
          }) || null,
      };
    }

    function snapshotRight(wrapper) {
      var parts = directRightParts(wrapper);
      return {
        content: parts.content ? parts.content.cloneNode(true) : null,
        toc: parts.toc ? parts.toc.cloneNode(true) : null,
        title: document.title,
      };
    }

    function replaceRight(wrapper, nextContent, nextToc) {
      var current = directRightParts(wrapper);
      var insertedContent;

      if (!wrapper || !nextContent || !current.content) return false;

      insertedContent = nextContent.cloneNode(true);
      current.content.replaceWith(insertedContent);

      if (nextToc) {
        if (current.toc) {
          current.toc.replaceWith(nextToc.cloneNode(true));
        } else {
          insertedContent.insertAdjacentElement("afterend", nextToc.cloneNode(true));
        }
      } else if (current.toc) {
        current.toc.remove();
      }

      return true;
    }

    function showMainSidebar(wrapper) {
      var header = wrapper && wrapper.querySelector(
        '[data-testid="docs-sidebar/section-header"]'
      );
      var button = header && header.querySelector("button");
      if (button) button.click();
    }

    function markActiveUtility(wrapper, pathname) {
      var sidebar = wrapper && wrapper.querySelector('[data-sidebar-nav="true"]');
      Array.from(
        sidebar
          ? sidebar.querySelectorAll(
              '[data-system-utilities-group="true"] a[data-system-utility][href]'
            )
          : []
      ).forEach(function (link) {
        var active = normalizePath(link.href) === pathname;
        link.setAttribute("aria-current", active ? "page" : "false");
        link.classList.toggle("text-gray-1000", active);
        link.classList.toggle("bg-gray-200", active);
        link.classList.toggle("active:bg-gray-300", active);
        link.classList.toggle("hover:bg-gray-100", !active);
        link.classList.toggle("focus-visible:bg-gray-100", !active);
      });
    }

    function refreshSidebar() {
      window.requestAnimationFrame(function () {
        if (typeof window.initContextSlidingDocsSidebar === "function") {
          window.initContextSlidingDocsSidebar();
        }
      });
    }

    async function loadStaticPage(pathname) {
      var cached = pageCache.get(pathname);
      var response;
      var html;
      var parsed;
      var wrapper;
      var parts;
      var result;

      if (cached) {
        return {
          content: cached.content.cloneNode(true),
          toc: cached.toc ? cached.toc.cloneNode(true) : null,
          title: cached.title,
        };
      }

      response = await fetch(pathname, { cache: "no-store" });
      if (!response.ok) {
        throw new Error(
          "Página HTML estática indisponível para " + pathname + " (" + response.status + ")."
        );
      }

      html = await response.text();
      parsed = new DOMParser().parseFromString(html, "text/html");
      wrapper = parsed.querySelector(
        "main.layout-module__FPY_ma__main > .layout-module__FPY_ma__wrapper"
      );
      parts = directRightParts(wrapper);
      if (!parts.content) {
        throw new Error("Conteúdo direito ausente na página HTML estática " + pathname + ".");
      }

      result = {
        content: parts.content.cloneNode(true),
        toc: parts.toc ? parts.toc.cloneNode(true) : null,
        title: parsed.title || "ILLUMINATI DARK WEB MONITORING",
      };
      pageCache.set(pathname, {
        content: result.content.cloneNode(true),
        toc: result.toc ? result.toc.cloneNode(true) : null,
        title: result.title,
      });
      return result;
    }

    async function renderUtility(url) {
      var pathname = normalizePath(url);
      var currentSequence = ++sequence;
      var wrapper = getWrapper();
      var parts;

      if (!wrapper || !utilityRoutes.has(pathname)) return false;

      showMainSidebar(wrapper);
      wrapper.setAttribute("aria-busy", "true");
      try {
        parts = await loadStaticPage(pathname);
        if (currentSequence !== sequence) return true;

        wrapper = getWrapper();
        if (!wrapper || !replaceRight(wrapper, parts.content, parts.toc)) {
          throw new Error("Não foi possível substituir o conteúdo direito da documentação.");
        }

        wrapper.removeAttribute("aria-busy");
        markActiveUtility(wrapper, pathname);
        document.title = parts.title;
        document.body.setAttribute("data-docs-route", pathname.slice(1));
        document.body.setAttribute(
          "data-docs-system-utility",
          pathname.split("/").pop()
        );
        refreshSidebar();
        window.scrollTo({ top: 0, behavior: "instant" });
        document.dispatchEvent(
          new CustomEvent("docs:content-updated", {
            detail: { pathname: pathname, source: "static-html" },
          })
        );
        return true;
      } catch (error) {
        wrapper = getWrapper();
        if (wrapper) wrapper.removeAttribute("aria-busy");
        console.error(error);
        return false;
      }
    }

    function restoreBase(base) {
      var wrapper = getWrapper();
      if (!wrapper || !base || !base.snapshot.content) return;
      replaceRight(wrapper, base.snapshot.content, base.snapshot.toc);
      document.title = base.snapshot.title;
      document.body.removeAttribute("data-docs-system-utility");
      markActiveUtility(wrapper, "");
      refreshSidebar();
    }

    function initSystemUtilitiesSpa() {
      var wrapper;
      var base;
      var initialPath;

      if (!document.body || document.body.dataset.page !== "docs") return;
      wrapper = getWrapper();
      if (!wrapper) return;

      initialPath = normalizePath(location.href);
      base = {
        pathname: initialPath,
        snapshot: snapshotRight(wrapper),
      };

      if (isUtilityRoute(initialPath)) {
        showMainSidebar(wrapper);
        markActiveUtility(wrapper, initialPath);
        refreshSidebar();
      }

      document.addEventListener("click", function (event) {
        var link = event.target.closest && event.target.closest(
          "a[data-system-utility][href]"
        );
        var url;

        if (
          !link ||
          event.defaultPrevented ||
          (typeof event.button === "number" && event.button !== 0) ||
          event.metaKey ||
          event.ctrlKey ||
          event.shiftKey ||
          event.altKey ||
          link.target
        ) {
          return;
        }

        url = new URL(link.href, location.href);
        if (url.origin !== location.origin || !isUtilityRoute(url)) return;

        event.preventDefault();
        if (normalizePath(location.href) !== normalizePath(url)) {
          history.pushState({ docsStaticUtility: normalizePath(url) }, "", url);
        }
        renderUtility(url);
      });

      window.addEventListener("popstate", function () {
        var pathname = normalizePath(location.href);
        if (isUtilityRoute(pathname)) {
          renderUtility(new URL(location.href));
          return;
        }
        if (!isUtilityRoute(base.pathname) && pathname === base.pathname) {
          restoreBase(base);
        }
      });
    }

    function startAfterDocsChromeReady() {
      function run() {
        if (
          document.body &&
          document.body.dataset.page === "docs" &&
          document.body.hasAttribute("data-docs-chrome-loading")
        ) {
          window.addEventListener("docs:sidebar-ready", initSystemUtilitiesSpa, { once: true });
          return;
        }
        initSystemUtilitiesSpa();
      }

      if (document.readyState === "loading") {
        document.addEventListener("DOMContentLoaded", run, { once: true });
      } else {
        run();
      }
    }

    startAfterDocsChromeReady();
  })();

  """

  # Normalize checkout line endings so the served bytes are always
  # the LF form extracted from the bundle.
  @js String.replace(@raw, "\r\n", "\n")
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  @doc "The generated JavaScript for this script."
  def js, do: @js

  @doc "The generated JavaScript as a base64 data URI, ready to serve."
  def data_uri, do: @data_uri
end
