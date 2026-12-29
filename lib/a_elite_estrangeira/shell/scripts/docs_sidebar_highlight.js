  function ensureDocsSidebarActiveVisible(docsSidebar, immediate) {
    var activeItem;
    var activeRect;
    var maxScroll;
    var navRect;
    var nextScroll;

    if (!docsSidebar || !docsSidebar.isConnected) {
      return;
    }

    var activeItems = Array.from(docsSidebar.querySelectorAll(
      'a[aria-current="page"], a[aria-current="true"], button[aria-current="page"], button[aria-current="true"]'
    ));
    activeItem = activeItems.find(function (item) {
      return !item.closest("[inert]") && item.getClientRects().length > 0;
    }) || activeItems[0];
    if (!activeItem) {
      return;
    }

    navRect = docsSidebar.getBoundingClientRect();
    activeRect = activeItem.getBoundingClientRect();

    nextScroll = docsSidebar.scrollTop +
      (activeRect.top + activeRect.height / 2) -
      (navRect.top + navRect.height / 2);

    maxScroll = Math.max(0, docsSidebar.scrollHeight - docsSidebar.clientHeight);
    nextScroll = Math.max(0, Math.min(maxScroll, nextScroll));

    if (Math.abs(nextScroll - docsSidebar.scrollTop) < 1) return;

    if (typeof docsSidebar.scrollTo === "function") {
      docsSidebar.scrollTo({
        top: nextScroll,
        behavior: immediate ? "auto" : "smooth",
      });
    } else {
      docsSidebar.scrollTop = nextScroll;
    }
  }

  function scheduleDocsSidebarActiveFollow(docsSidebar, immediate) {
    if (!docsSidebar || docsSidebar._docsActiveFollowFrame) {
      return;
    }

    docsSidebar._docsActiveFollowFrame = window.requestAnimationFrame(function () {
      docsSidebar._docsActiveFollowFrame = null;
      ensureDocsSidebarActiveVisible(docsSidebar, immediate);
    });
  }

  function setupDocsSidebarActiveFollow(docsSidebar) {
    if (!docsSidebar || docsSidebar._docsActiveFollowObserver) {
      scheduleDocsSidebarActiveFollow(docsSidebar, true);
      return;
    }

    docsSidebar._docsActiveFollowObserver = new MutationObserver(function (mutations) {
      var changedCurrent = mutations.some(function (mutation) {
        return mutation.type === "attributes" && mutation.attributeName === "aria-current";
      });

      if (changedCurrent) {
        scheduleDocsSidebarActiveFollow(docsSidebar, false);
      }
    });
    docsSidebar._docsActiveFollowObserver.observe(docsSidebar, {
      subtree: true,
      attributes: true,
      attributeFilter: ["aria-current"],
    });

    scheduleDocsSidebarActiveFollow(docsSidebar, true);
  }

  var docsSidebarSkeletonState = {
    primed: false,
    siteReady: false,
    siteReadyAt: 0,
    windowLoaded: document.readyState === "complete",
    releaseTimer: null,
    sidebarObserver: null,
    pageSkeletonObserver: null,
    sidebarHadInert: false,
    headerRightHadInert: false,
  };

  function getDocsSidebar() {
    return document.querySelector(
      'body[data-page="docs"] [data-sidebar-nav="true"]'
    );
  }

  function getDocsHeaderRight() {
    return document.querySelector(
      'body[data-page="docs"] [data-navigation-header] .header_right__RkxkJ'
    );
  }

  function setSkeletonVisible(node, visible) {
    if (!node || !node.setAttribute) return;
    if (visible) {
      node.setAttribute("data-skeleton-visible", "true");
    } else {
      node.removeAttribute("data-skeleton-visible");
    }
  }

  function setupSidebarSkeletonVisibility(docsSidebar) {
    var targets;

    if (!docsSidebar) return;
    if (docsSidebarSkeletonState.sidebarObserver) {
      docsSidebarSkeletonState.sidebarObserver.disconnect();
      docsSidebarSkeletonState.sidebarObserver = null;
    }

    targets = Array.from(
      docsSidebar.querySelectorAll(
        'button:has([data-search-icon="true"]), [data-sidebar-category="true"] > div:first-child, ul a, ul button'
      )
    );

    if (typeof window.IntersectionObserver !== "function") {
      targets.forEach(function (node) { setSkeletonVisible(node, true); });
      return;
    }

    docsSidebarSkeletonState.sidebarObserver = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (entry) {
          setSkeletonVisible(
            entry.target,
            entry.isIntersecting && entry.intersectionRatio > 0
          );
        });
      },
      { root: docsSidebar, rootMargin: "0px", threshold: 0.01 }
    );

    targets.forEach(function (node) {
      docsSidebarSkeletonState.sidebarObserver.observe(node);
    });
  }

  function setupPageSkeletonVisibility() {
    var cards = Array.from(
      document.querySelectorAll(
        'body[data-page="docs"] [data-system-utilities-card-grid="true"] > [data-system-utility-card]'
      )
    );

    if (docsSidebarSkeletonState.pageSkeletonObserver) {
      docsSidebarSkeletonState.pageSkeletonObserver.disconnect();
      docsSidebarSkeletonState.pageSkeletonObserver = null;
    }

    if (!cards.length) return;

    if (typeof window.IntersectionObserver !== "function") {
      cards.forEach(function (card) { setSkeletonVisible(card, true); });
      return;
    }

    docsSidebarSkeletonState.pageSkeletonObserver = new IntersectionObserver(
      function (entries) {
        entries.forEach(function (entry) {
          setSkeletonVisible(
            entry.target,
            entry.isIntersecting && entry.intersectionRatio > 0
          );
        });
      },
      { root: null, rootMargin: "0px", threshold: 0.01 }
    );

    cards.forEach(function (card) {
      docsSidebarSkeletonState.pageSkeletonObserver.observe(card);
    });
  }

  function lockSkeletonInteractions(docsSidebar) {
    var headerRight = getDocsHeaderRight();

    if (docsSidebar) {
      docsSidebarSkeletonState.sidebarHadInert = docsSidebar.hasAttribute("inert");
      if (!docsSidebarSkeletonState.sidebarHadInert) docsSidebar.setAttribute("inert", "");
      docsSidebar.setAttribute("data-skeleton-interaction-lock", "true");
    }

    if (headerRight) {
      docsSidebarSkeletonState.headerRightHadInert = headerRight.hasAttribute("inert");
      if (!docsSidebarSkeletonState.headerRightHadInert) headerRight.setAttribute("inert", "");
      headerRight.setAttribute("data-skeleton-interaction-lock", "true");
    }
  }

  function unlockSkeletonInteractions(docsSidebar) {
    var headerRight = getDocsHeaderRight();

    if (docsSidebar) {
      if (!docsSidebarSkeletonState.sidebarHadInert) docsSidebar.removeAttribute("inert");
      docsSidebar.removeAttribute("data-skeleton-interaction-lock");
    }

    if (headerRight) {
      if (!docsSidebarSkeletonState.headerRightHadInert) headerRight.removeAttribute("inert");
      headerRight.removeAttribute("data-skeleton-interaction-lock");
    }
  }

  function primeDocsSidebarSkeleton() {
    var docsSidebar = getDocsSidebar();

    if (!docsSidebar || docsSidebarSkeletonState.primed) {
      return;
    }

    docsSidebarSkeletonState.primed = true;
    if (document.body) {
      document.body.setAttribute("data-docs-chrome-loading", "true");
      document.body.setAttribute("data-docs-content-loading", "true");
    }
    docsSidebar.setAttribute("data-sidebar-loading", "true");
    docsSidebar.setAttribute("aria-busy", "true");
    lockSkeletonInteractions(docsSidebar);
    setupSidebarSkeletonVisibility(docsSidebar);
    setupPageSkeletonVisibility();
  }

  function releaseDocsSidebarSkeleton() {
    var docsSidebar = getDocsSidebar();

    if (!docsSidebar) {
      return;
    }

    if (docsSidebarSkeletonState.sidebarObserver) {
      docsSidebarSkeletonState.sidebarObserver.disconnect();
      docsSidebarSkeletonState.sidebarObserver = null;
    }
    Array.from(docsSidebar.querySelectorAll("[data-skeleton-visible]")).forEach(function (node) {
      node.removeAttribute("data-skeleton-visible");
    });

    unlockSkeletonInteractions(docsSidebar);
    docsSidebar.removeAttribute("data-sidebar-loading");
    docsSidebar.removeAttribute("aria-busy");
    docsSidebar.setAttribute("data-sidebar-loaded", "true");
    if (document.body) {
      document.body.removeAttribute("data-docs-chrome-loading");
      document.body.removeAttribute("data-docs-content-loading");
    }
    window.dispatchEvent(new Event("docs:sidebar-ready"));
    window.dispatchEvent(new Event("docs:content-ready"));
  }

  function maybeReleaseDocsSidebarSkeleton() {
    var elapsedSinceSiteReady;
    var delay;

    if (
      !docsSidebarSkeletonState.primed ||
      !docsSidebarSkeletonState.siteReady ||
      !docsSidebarSkeletonState.windowLoaded ||
      docsSidebarSkeletonState.releaseTimer
    ) {
      return;
    }

    elapsedSinceSiteReady = Math.max(
      0,
      performance.now() - docsSidebarSkeletonState.siteReadyAt
    );
    delay = Math.max(0, 220 - elapsedSinceSiteReady);
    docsSidebarSkeletonState.releaseTimer = window.setTimeout(function () {
      docsSidebarSkeletonState.releaseTimer = null;
      window.requestAnimationFrame(function () {
        releaseDocsSidebarSkeleton();
      });
    }, delay);
  }

  function setupDocsSidebarSkeletonLifecycle() {
    primeDocsSidebarSkeleton();

    if (document.documentElement.classList.contains("site-ready")) {
      docsSidebarSkeletonState.siteReady = true;
      docsSidebarSkeletonState.siteReadyAt = performance.now();
    } else {
      window.addEventListener(
        "site:ready",
        function () {
          docsSidebarSkeletonState.siteReady = true;
          docsSidebarSkeletonState.siteReadyAt = performance.now();
          maybeReleaseDocsSidebarSkeleton();
        },
        { once: true }
      );
    }

    if (document.readyState === "complete") {
      docsSidebarSkeletonState.windowLoaded = true;
    } else {
      window.addEventListener(
        "load",
        function () {
          docsSidebarSkeletonState.windowLoaded = true;
          maybeReleaseDocsSidebarSkeleton();
        },
        { once: true }
      );
    }

    maybeReleaseDocsSidebarSkeleton();
  }

  function setupDocsSidebar() {
    var docsSidebar = getDocsSidebar();
    var docsSections;

    if (!docsSidebar) {
      return;
    }

    setupDocsSidebarActiveFollow(docsSidebar);

    if (!docsSidebar.hasAttribute("data-docs-brand-snap-ready")) {
      docsSidebar.setAttribute("data-docs-brand-snap-ready", "true");
      docsSidebar.addEventListener("pointerover", function (event) {
        var target = event.target.closest("a, button");
        var label;
        var previousLabel;

        if (
          !target ||
          !docsSidebar.contains(target) ||
          (event.relatedTarget && target.contains(event.relatedTarget))
        ) {
          return;
        }

        if (
          target.matches('[data-revo-has-submenu="true"]') ||
          target.closest('[data-revo-sidebar-detail="true"] [data-testid="docs-sidebar/section-header"]')
        ) {
          return;
        }

        label = target.querySelector(":scope > span.text-heading-14");
        if (!label) {
          return;
        }

        previousLabel = docsSidebar._docsBrandSnapLabel;
        if (previousLabel && previousLabel !== label) {
          previousLabel.removeAttribute("data-docs-brand-snap");
        }

        docsSidebar._docsBrandSnapLabel = label;
        label.removeAttribute("data-docs-brand-snap");
        void label.offsetWidth;
        label.setAttribute("data-docs-brand-snap", "true");
      });
      docsSidebar.addEventListener("animationend", function (event) {
        if (
          event.animationName === "brand-fade-scan" &&
          event.target.hasAttribute("data-docs-brand-snap")
        ) {
          event.target.removeAttribute("data-docs-brand-snap");
          if (docsSidebar._docsBrandSnapLabel === event.target) {
            docsSidebar._docsBrandSnapLabel = null;
          }
        }
      });
      docsSidebar.addEventListener("animationcancel", function (event) {
        if (event.target.hasAttribute("data-docs-brand-snap")) {
          event.target.removeAttribute("data-docs-brand-snap");
          if (docsSidebar._docsBrandSnapLabel === event.target) {
            docsSidebar._docsBrandSnapLabel = null;
          }
        }
      });
      docsSidebar.addEventListener("pointerleave", function () {
        var label = docsSidebar._docsBrandSnapLabel;
        if (label) {
          label.removeAttribute("data-docs-brand-snap");
          docsSidebar._docsBrandSnapLabel = null;
        }
      });
    }

    docsSections = Array.from(docsSidebar.querySelectorAll("ul")).filter(
      function (section) {
        return section.querySelector("a");
      }
    );
    docsSidebar.setAttribute(
      "data-context-highlight-sections",
      String(docsSections.length)
    );
    docsSections.forEach(function (section) {
      section.setAttribute(
        "data-context-highlight-variant",
        "docs-sidebar"
      );
      setupGroup(
        section,
        Array.from(section.querySelectorAll("a, button")),
        {
          persist: true,
          initializeFromCurrent: true,
          restoreSelected: true,
          trackResize: false,
        }
      );
    });
  }

  document.addEventListener("docs:content-updated", function () {
    setupDocsSidebar();
    setupPageSkeletonVisibility();
  });

  function initContextSlidingHighlight() {
    setupDocsSidebar();
  }

  window.initContextSlidingDocsSidebar = setupDocsSidebar;

  setupDocsSidebarSkeletonLifecycle();

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initContextSlidingHighlight);
  } else {
    initContextSlidingHighlight();
  }
})();


}catch(e){console.error('ContextSlidingHighlight',e)}
});
