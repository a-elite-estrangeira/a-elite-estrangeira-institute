defmodule AEliteEstrangeiraWeb.ContextSlidingHighlight do
  @moduledoc """
  Context sliding highlight. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  08-context-sliding-highlight.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 08-context-sliding-highlight.js */
  (function () {
    var groupAttribute = "data-context-sliding-highlight";
    var visibleAttribute = "data-context-highlight-visible";

    function isInside(target, node) {
      return Boolean(
        target &&
          node &&
          node.nodeType &&
          (target === node || target.contains(node))
      );
    }

    function setHighlight(group, target, immediate) {
      var geometryTarget;
      var groupRect;
      var padding;
      var targetRect;

      if (!group || !target || !target.isConnected) {
        group && group.setAttribute(visibleAttribute, "false");
        return;
      }

      geometryTarget = target;
      if (group.getAttribute("data-context-highlight-geometry") === "icon") {
        geometryTarget =
          target.querySelector(".navigation-menu_icons__8b2lC") ||
          target.querySelector(".navigation-menu_icon__xsndA") ||
          target;
      }

      groupRect = group.getBoundingClientRect();
      padding = Number(group.getAttribute("data-context-highlight-padding")) || 0;
      targetRect = geometryTarget.getBoundingClientRect();

      if (immediate) {
        group.style.setProperty("--context-highlight-duration", "0ms");
      }

      group.style.setProperty(
        "--context-highlight-x",
        targetRect.left - groupRect.left + group.scrollLeft - padding + "px"
      );
      group.style.setProperty(
        "--context-highlight-y",
        targetRect.top - groupRect.top + group.scrollTop - padding + "px"
      );
      group.style.setProperty(
        "--context-highlight-width",
        targetRect.width + padding * 2 + "px"
      );
      group.style.setProperty(
        "--context-highlight-height",
        targetRect.height + padding * 2 + "px"
      );
      group.setAttribute(visibleAttribute, "true");

      if (immediate) {
        window.requestAnimationFrame(function () {
          group.style.setProperty("--context-highlight-duration", "240ms");
        });
      }
    }

    function getNavigationSpinMotion(previousTarget, nextTarget) {
      var previousIcon;
      var previousRect;
      var nextIcon;
      var nextRect;
      var deltaX;
      var deltaY;
      var primaryDelta;

      if (!previousTarget || !nextTarget) {
        return { axis: "y", distance: 1800 };
      }

      previousIcon =
        previousTarget.querySelector(".navigation-menu_icon__xsndA") ||
        previousTarget;
      nextIcon =
        nextTarget.querySelector(".navigation-menu_icon__xsndA") || nextTarget;
      previousRect = previousIcon.getBoundingClientRect();
      nextRect = nextIcon.getBoundingClientRect();
      deltaX =
        nextRect.left +
        nextRect.width / 2 -
        (previousRect.left + previousRect.width / 2);
      deltaY =
        nextRect.top +
        nextRect.height / 2 -
        (previousRect.top + previousRect.height / 2);

      primaryDelta =
        Math.abs(deltaY) > Math.abs(deltaX) ? deltaY : deltaX;

      return {
        axis: "y",
        distance: primaryDelta >= 0 ? 1800 : -1800,
      };
    }

    function getNavigationCurrentRotation(host) {
      var rotationTarget =
        host.querySelector(".navigation-menu_icon__xsndA") || host;
      var computedRotation = window.getComputedStyle(rotationTarget).rotate;
      var angleMatch =
        computedRotation && computedRotation.match(/(-?\d+(?:\.\d+)?)deg/);
      var axisMatch =
        computedRotation &&
        computedRotation.match(/(?:^|\s)([xyz])\s/i);

      return {
        angle: angleMatch ? Number(angleMatch[1]) : 0,
        axis:
          (axisMatch && axisMatch[1].toLowerCase()) ||
          host.getAttribute("data-context-icon-spin-axis") ||
          "y",
      };
    }

    function getNavigationSpinEnd(currentRotation, spinDistance) {
      var direction = spinDistance >= 0 ? 1 : -1;
      var normalizedRotation =
        ((currentRotation % 360) + 360) % 360;
      var frontFacingCorrection =
        direction > 0
          ? (360 - normalizedRotation) % 360
          : normalizedRotation;

      return (
        currentRotation +
        direction * (1800 + frontFacingCorrection)
      );
    }

    function animateNavigationOriginalIcon(previousTarget, nextTarget) {
      var currentRotation;
      var host;
      var rotationTarget;
      var spinMotion;
      var spinEnd;
      var wasSpinning;

      if (
        !nextTarget ||
        window.matchMedia("(prefers-reduced-motion: reduce)").matches
      ) {
        return;
      }

      host =
        nextTarget.querySelector(".navigation-menu_icons__8b2lC") ||
        nextTarget.querySelector(".navigation-menu_icon__xsndA");
      if (!host) {
        return;
      }

      rotationTarget =
        host.querySelector(".navigation-menu_icon__xsndA") || host;
      wasSpinning =
        host.getAttribute("data-context-icon-spinning") === "true" ||
        host.getAttribute("data-context-icon-microphone-spinning") === "true";
      currentRotation = getNavigationCurrentRotation(host);
      spinMotion = getNavigationSpinMotion(previousTarget, nextTarget);

      if (wasSpinning && typeof host._contextIconSpinReset === "function") {
        host._contextIconSpinReset();
      } else {
        currentRotation.angle = 0;
      }

      currentRotation.axis = spinMotion.axis;
      spinEnd = getNavigationSpinEnd(
        currentRotation.angle,
        spinMotion.distance
      );

      host.setAttribute(
        "data-context-icon-spin-direction",
        spinMotion.distance >= 0 ? "1" : "-1"
      );
      host.setAttribute("data-context-icon-spin-axis", spinMotion.axis);
      host.style.setProperty(
        "--context-icon-spin-start",
        spinMotion.axis + " " + currentRotation.angle + "deg"
      );
      host.style.setProperty(
        "--context-icon-spin-end",
        spinMotion.axis + " " + spinEnd + "deg"
      );
      rotationTarget.getBoundingClientRect();
      host.setAttribute("data-context-icon-spinning", "true");

      function resetNavigationIconSpin() {
        host.removeEventListener("animationend", finishNavigationIconSpin);
        host.removeAttribute("data-context-icon-spinning");
        host._contextIconSpinReset = null;
      }

      function finishNavigationIconSpin(event) {
        if (
          event.target !== rotationTarget ||
          event.animationName !== "context-navigation-original-icon-spin"
        ) {
          return;
        }

        resetNavigationIconSpin();
      }

      host._contextIconSpinReset = resetNavigationIconSpin;
      host.addEventListener("animationend", finishNavigationIconSpin);
    }

    function microphoneSvgMarkup() {
      return (
        '<svg data-testid="geist-icon" aria-hidden="true" width="16" height="16" ' +
        'viewBox="0 0 16 16" fill="none" stroke="currentColor" ' +
        'stroke-width="1.5" stroke-linecap="round" stroke-linejoin="round">' +
        '<rect x="5.25" y="1.25" width="5.5" height="8.5" rx="2.75"></rect>' +
        '<path d="M3.5 7.75a4.5 4.5 0 0 0 9 0"></path>' +
        '<path d="M8 12.25v2.5"></path>' +
        '<path d="M5.5 14.75h5"></path>' +
        "</svg>"
      );
    }

    function animateNavigationMicrophone(host) {
      var currentRotation;
      var normalizedRotation;
      var rotationTarget;
      var spinEnd;

      if (
        !host ||
        window.matchMedia("(prefers-reduced-motion: reduce)").matches
      ) {
        return;
      }

      rotationTarget =
        host.querySelector(".navigation-menu_icon__xsndA") || host;
      currentRotation = getNavigationCurrentRotation(host);

      if (typeof host._contextIconSpinReset === "function") {
        host._contextIconSpinReset();
      }

      normalizedRotation =
        ((currentRotation.angle % 360) + 360) % 360;
      spinEnd =
        currentRotation.angle - 1080 - normalizedRotation;

      host.setAttribute("data-context-icon-spin-axis", "y");
      host.setAttribute("data-context-icon-spin-direction", "-1");
      host.style.setProperty(
        "--context-icon-microphone-start",
        "y " + currentRotation.angle + "deg"
      );
      host.style.setProperty(
        "--context-icon-microphone-end",
        "y " + spinEnd + "deg"
      );
      rotationTarget.getBoundingClientRect();
      host.setAttribute(
        "data-context-icon-microphone-spinning",
        "true"
      );

      function resetMicrophoneSpin() {
        host.removeEventListener("animationend", finishMicrophoneSpin);
        host.removeAttribute("data-context-icon-microphone-spinning");
        host._contextIconSpinReset = null;
      }

      function finishMicrophoneSpin(event) {
        if (
          event.target !== rotationTarget ||
          event.animationName !==
            "context-navigation-microphone-reverse-spin"
        ) {
          return;
        }

        resetMicrophoneSpin();
      }

      host._contextIconSpinReset = resetMicrophoneSpin;
      host.addEventListener("animationend", finishMicrophoneSpin);
    }

    function setupNavigationMicrophoneAction(panel) {
      if (
        !panel ||
        panel.getAttribute("data-context-microphone-ready") === "true"
      ) {
        return;
      }

      panel.setAttribute("data-context-microphone-ready", "true");
      panel.addEventListener("contextmenu", function (event) {
        var host;
        var icon;
        var svg =
          event.target &&
          event.target.closest &&
          event.target.closest("svg");
        var target =
          svg &&
          svg.closest(".navigation-menu_menuSubLink__jde_U");

        if (!target || !panel.contains(target)) {
          return;
        }

        icon = svg.closest(".navigation-menu_icon__xsndA");
        host =
          target.querySelector(".navigation-menu_icons__8b2lC") ||
          icon;

        if (!icon || !host) {
          return;
        }

        event.preventDefault();
        event.stopPropagation();

        icon.innerHTML = microphoneSvgMarkup();
        host.setAttribute("data-context-icon-mode", "microphone");
        animateNavigationMicrophone(host);
      });
    }

    function setupGroup(group, targets, options) {
      var activeTarget = null;
      var hoveredTarget = null;
      var previousTarget = null;
      var resizeFrame = null;
      var selectedTarget = null;
      var existingController;

      if (!group || !targets.length) {
        return;
      }

      existingController = group._contextHighlightController;
      if (existingController) {
        if (typeof existingController.updateTargets === "function") {
          existingController.updateTargets(targets);
        } else {
          existingController.refreshSelectedTarget();
        }
        return;
      }

      options = options || {};
      group.setAttribute(groupAttribute, "");

      function findSelectedTarget() {
        return (
          targets.find(function (target) {
            var current = target.getAttribute("aria-current");
            return current === "page" || current === "true";
          }) || null
        );
      }

      selectedTarget = findSelectedTarget();

      function targetFromNode(node) {
        return targets.find(function (target) {
          return isInside(target, node);
        }) || null;
      }

      function focusedTarget() {
        return targetFromNode(document.activeElement);
      }

      function hideHighlight() {
        group.setAttribute(visibleAttribute, "false");
      }

      function transitionToTarget(target, immediate) {
        if (options.animateIcons && previousTarget !== target) {
          animateNavigationOriginalIcon(previousTarget, target);
        }

        targets.forEach(function (candidate) {
          if (candidate !== target) {
            candidate.removeAttribute("data-context-highlight-active");
          }
        });

        activeTarget = target;
        activeTarget.setAttribute("data-context-highlight-active", "true");
        previousTarget = target;
        setHighlight(group, target, Boolean(immediate));
      }

      function restoreSelectedTarget() {
        if (!options.restoreSelected || !selectedTarget) {
          return false;
        }

        transitionToTarget(selectedTarget, false);
        return true;
      }

      function refreshSelectedTarget() {
        var focused = focusedTarget();

        selectedTarget = findSelectedTarget();
        if (hoveredTarget || focused) {
          return;
        }

        if (selectedTarget) {
          transitionToTarget(selectedTarget, true);
          return;
        }

        targets.forEach(function (target) {
          target.removeAttribute("data-context-highlight-active");
        });
        activeTarget = null;
        previousTarget = null;
        hideHighlight();
      }

      function restoreAfterPointerLeave() {
        hoveredTarget = null;

        if (restoreSelectedTarget()) {
          return;
        }

        if (options.persist && activeTarget) {
          setHighlight(group, activeTarget, false);
          return;
        }

        if (options.clearActiveOnLeave && activeTarget) {
          activeTarget.removeAttribute("data-context-highlight-active");
          activeTarget = null;
        }

        previousTarget = null;
        hideHighlight();
      }

      function updateTargets(nextTargets) {
        var next = Array.isArray(nextTargets) ? nextTargets.filter(Boolean) : [];
        if (activeTarget && next.indexOf(activeTarget) === -1) {
          activeTarget.removeAttribute("data-context-highlight-active");
          activeTarget = null;
        }
        if (hoveredTarget && next.indexOf(hoveredTarget) === -1) hoveredTarget = null;
        if (previousTarget && next.indexOf(previousTarget) === -1) previousTarget = null;
        targets = next;
        refreshSelectedTarget();
      }

      function scheduleRefresh() {
        if (resizeFrame) {
          return;
        }

        resizeFrame = window.requestAnimationFrame(function () {
          resizeFrame = null;
          if (
            hoveredTarget ||
            focusedTarget() ||
            (options.restoreSelected && selectedTarget) ||
            (options.persist && activeTarget)
          ) {
            setHighlight(
              group,
              hoveredTarget ||
                focusedTarget() ||
                (options.restoreSelected && selectedTarget) ||
                activeTarget,
              true
            );
          } else {
            hideHighlight();
          }
        });
      }

      group.addEventListener("pointerover", function (event) {
        var target = targetFromNode(event.target);

        if (!target || isInside(target, event.relatedTarget)) {
          return;
        }

        hoveredTarget = target;
        transitionToTarget(target);
      });

      if (options.trackPointerPosition) {
        group.addEventListener(
          "pointermove",
          function (event) {
            var pointNode = document.elementFromPoint(
              event.clientX,
              event.clientY
            );
            var target =
              targetFromNode(pointNode) || targetFromNode(event.target);

            if (!target || target === hoveredTarget) {
              return;
            }

            hoveredTarget = target;
            transitionToTarget(target);
          },
          { passive: true }
        );
      }

      /*
       * Restore the selected page only when the pointer exits the entire list.
       * Adjacent rows have a small visual gap; pointerout on each row would
       * otherwise snap the highlight back to aria-current while crossing it.
       */
      group.addEventListener("pointerleave", restoreAfterPointerLeave);

      group.addEventListener("focusin", function (event) {
        var target = targetFromNode(event.target);

        if (target) {
          transitionToTarget(target);
        }
      });

      group.addEventListener("focusout", function (event) {
        if (!group.contains(event.relatedTarget)) {
          if (restoreSelectedTarget()) {
            return;
          }

          if (options.persist && activeTarget) {
            setHighlight(group, activeTarget, false);
            return;
          }

          if (options.clearActiveOnLeave && activeTarget) {
            activeTarget.removeAttribute("data-context-highlight-active");
            activeTarget = null;
          }

          previousTarget = null;
          hideHighlight();
        }
      });

      group.addEventListener("scroll", scheduleRefresh, { passive: true });
      if (options.trackResize !== false) {
        window.addEventListener("resize", scheduleRefresh);
      }

      group._contextHighlightRefresh = scheduleRefresh;
      group._contextHighlightController = {
        refreshSelectedTarget: refreshSelectedTarget,
        scheduleRefresh: scheduleRefresh,
        updateTargets: updateTargets,
      };

      if (options.initializeFromCurrent && selectedTarget) {
        window.requestAnimationFrame(function () {
          transitionToTarget(selectedTarget, true);
        });
      } else {
        hideHighlight();
      }
    }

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

      // Acompanha o item selecionado mantendo-o no centro vertical da sidebar.
      // Assim a barra de rolagem lateral não fica presa no topo ou no rodapé
      // quando o usuário alterna entre itens distantes da documentação.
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
        // Um único estado de boot é aplicado no mesmo task ao header, sidebar e
        // conteúdo central; o browser só pode pintar depois que todos estiverem
        // marcados, evitando o header entrar um frame depois do sidebar.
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

          // Itens que abrem um segundo nível e o cabeçalho de retorno precisam
          // permanecer integralmente legíveis; não aplique o scan/fade neles.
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
      // Conteúdo SPA também pode substituir os itens do segundo nível da sidebar.
      // Atualiza a lista de alvos do mesmo controlador para manter o Sliding Highlight
      // funcional em Limpador de Histórico, Desinstalador e outros painéis dinâmicos.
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
