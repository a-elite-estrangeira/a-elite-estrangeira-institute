defmodule AEliteEstrangeiraWeb.UiOverlayManager do
  @moduledoc """
  UI overlay manager. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  00-ui-overlay-manager.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  The bundle header strict-mode directive is preserved at the top;
  only its obsolete bundle comment was dropped.
  """

  @raw ~S"""
  "use strict";

  /* 00-ui-overlay-manager.js */
  (function () {
    "use strict";

    if (window.UIOverlayManager) {
      return;
    }

    var registry = new Map();
    var active = new Set();
    var stack = [];
    var openerByName = new Map();
    var bodyOverflowSnapshot = null;

    function getDescriptor(name) {
      return registry.get(name) || null;
    }

    function removeFromStack(name) {
      stack = stack.filter(function (entry) {
        return entry !== name;
      });
    }

    function touchStack(name) {
      removeFromStack(name);
      stack.push(name);
    }

    function getActiveInGroup(group) {
      var index;

      for (index = stack.length - 1; index >= 0; index -= 1) {
        var name = stack[index];
        var descriptor = getDescriptor(name);

        if (active.has(name) && descriptor && descriptor.group === group) {
          return name;
        }
      }

      return null;
    }

    function getTop(predicate) {
      var index;

      for (index = stack.length - 1; index >= 0; index -= 1) {
        var name = stack[index];
        var descriptor = getDescriptor(name);

        if (!active.has(name) || !descriptor) {
          continue;
        }

        if (!predicate || predicate(descriptor, name)) {
          return name;
        }
      }

      return null;
    }

    function getState() {
      var groups = {};

      registry.forEach(function (descriptor) {
        if (descriptor.group && !Object.prototype.hasOwnProperty.call(groups, descriptor.group)) {
          groups[descriptor.group] = getActiveInGroup(descriptor.group);
        }
      });

      return {
        active: stack.filter(function (name) { return active.has(name); }),
        groups: groups,
        top: getTop(),
        blocking: Array.from(active).some(function (name) {
          var descriptor = getDescriptor(name);
          return Boolean(descriptor && descriptor.blocksScroll);
        }),
      };
    }

    function syncDocumentState() {
      var root = document.documentElement;
      var state = getState();

      if (!root) {
        return;
      }

      Object.keys(state.groups).forEach(function (group) {
        var attribute = "data-ui-overlay-" + group.replace(/[^a-z0-9_-]/gi, "-").toLowerCase();
        var value = state.groups[group];

        if (value) {
          root.setAttribute(attribute, value);
        } else {
          root.removeAttribute(attribute);
        }
      });

      if (state.active.length) {
        root.setAttribute("data-ui-overlay-stack", state.active.join(" "));
      } else {
        root.removeAttribute("data-ui-overlay-stack");
      }

      if (state.top) {
        root.setAttribute("data-ui-overlay-top", state.top);
      } else {
        root.removeAttribute("data-ui-overlay-top");
      }
    }

    function syncBodyScrollLock() {
      var body = document.body;
      var shouldLock = getState().blocking;

      if (!body) {
        return;
      }

      if (shouldLock && bodyOverflowSnapshot === null) {
        bodyOverflowSnapshot = body.style.overflow || "";
        body.style.overflow = "hidden";
        body.setAttribute("data-ui-overlay-scroll-lock", "true");
        return;
      }

      if (!shouldLock && bodyOverflowSnapshot !== null) {
        body.style.overflow = bodyOverflowSnapshot;
        bodyOverflowSnapshot = null;
        body.removeAttribute("data-ui-overlay-scroll-lock");
      }
    }

    function emitChange(reason, name, payload) {
      var detail = {
        reason: reason,
        name: name || null,
        payload: payload || null,
        state: getState(),
      };

      syncDocumentState();
      syncBodyScrollLock();

      if (typeof window.CustomEvent === "function") {
        document.dispatchEvent(new window.CustomEvent("ui-overlay:change", { detail: detail }));
      }
    }

    function resolveOpener(name, payload) {
      var descriptor = getDescriptor(name);
      var explicit = payload && payload.opener;
      var fallback = null;

      if (explicit && typeof explicit.focus === "function") {
        return explicit;
      }

      if (descriptor && typeof descriptor.getTrigger === "function") {
        fallback = descriptor.getTrigger(payload || {});
        if (fallback && typeof fallback.focus === "function") {
          return fallback;
        }
      }

      if (document.activeElement && typeof document.activeElement.focus === "function") {
        return document.activeElement;
      }

      return null;
    }

    function restoreFocus(name, payload) {
      var descriptor = getDescriptor(name);
      var target;

      if (!payload || payload.restoreFocus !== true) {
        return;
      }

      target = openerByName.get(name);

      if ((!target || typeof target.focus !== "function") && descriptor && typeof descriptor.getTrigger === "function") {
        target = descriptor.getTrigger(payload);
      }

      if (target && typeof target.focus === "function" && target.isConnected !== false) {
        try {
          target.focus();
        } catch (error) {}
      }
    }

    function close(name, payload) {
      var descriptor = getDescriptor(name);
      var result;

      if (!descriptor || !active.has(name)) {
        return false;
      }

      result = typeof descriptor.close === "function"
        ? descriptor.close(payload || {})
        : true;

      if (result === false) {
        return false;
      }

      active.delete(name);
      removeFromStack(name);
      emitChange("close", name, payload);
      restoreFocus(name, payload || {});
      openerByName.delete(name);
      return true;
    }

    function closeGroup(group, payload) {
      var names = stack.slice().reverse();
      var didClose = false;

      names.forEach(function (name) {
        var descriptor = getDescriptor(name);

        if (descriptor && descriptor.group === group && active.has(name)) {
          didClose = close(name, payload) || didClose;
        }
      });

      return didClose;
    }

    function closeAll(payload) {
      var names = stack.slice().reverse();
      var didClose = false;

      names.forEach(function (name) {
        if (active.has(name)) {
          didClose = close(name, payload) || didClose;
        }
      });

      return didClose;
    }

    function closeForOpen(name, descriptor, payload) {
      var names = stack.slice().reverse();
      var closeGroups = Array.isArray(descriptor.closeGroupsOnOpen)
        ? descriptor.closeGroupsOnOpen
        : [];
      var conflicts = Array.isArray(descriptor.conflicts)
        ? descriptor.conflicts
        : [];

      names.forEach(function (activeName) {
        var activeDescriptor = getDescriptor(activeName);
        var sameGroup = descriptor.group && activeDescriptor && descriptor.group === activeDescriptor.group;
        var groupedConflict = activeDescriptor && closeGroups.indexOf(activeDescriptor.group) !== -1;
        var namedConflict = conflicts.indexOf(activeName) !== -1;

        if (activeName !== name && (sameGroup || groupedConflict || namedConflict)) {
          close(activeName, {
            reason: "replaced-by:" + name,
            source: payload && payload.source,
            restoreFocus: false,
          });
        }
      });
    }

    function open(name, payload) {
      var descriptor = getDescriptor(name);
      var wasActive;
      var result;

      if (!descriptor) {
        return false;
      }

      wasActive = active.has(name);

      if (!wasActive) {
        closeForOpen(name, descriptor, payload || {});
        openerByName.set(name, resolveOpener(name, payload || {}));
      } else if (payload && payload.opener) {
        openerByName.set(name, payload.opener);
      }

      result = typeof descriptor.open === "function"
        ? descriptor.open(payload || {}, { refresh: wasActive })
        : true;

      if (result === false) {
        if (!wasActive) {
          openerByName.delete(name);
        }
        return false;
      }

      active.add(name);
      touchStack(name);
      emitChange(wasActive ? "refresh" : "open", name, payload);
      return true;
    }

    function toggle(name, payload) {
      if (active.has(name)) {
        return close(name, payload);
      }

      return open(name, payload);
    }

    function closeTop(payload) {
      var name = getTop(function (descriptor) {
        return descriptor.dismissOnEscape !== false;
      });

      if (!name) {
        return false;
      }

      return close(name, Object.assign({ reason: "escape", restoreFocus: true }, payload || {}));
    }

    function register(name, options) {
      if (!name || !options || typeof options !== "object") {
        throw new TypeError("UIOverlayManager.register requer nome e configuração.");
      }

      if (registry.has(name)) {
        throw new Error("Overlay já registrado: " + name);
      }

      registry.set(name, {
        group: options.group || null,
        blocksScroll: options.blocksScroll === true,
        dismissOnEscape: options.dismissOnEscape !== false,
        dismissOnOutsidePointer: options.dismissOnOutsidePointer === true,
        dismissOnScroll: options.dismissOnScroll === true,
        dismissOnResize: options.dismissOnResize === true,
        closeGroupsOnOpen: options.closeGroupsOnOpen || [],
        conflicts: options.conflicts || [],
        getBoundary: options.getBoundary,
        getTrigger: options.getTrigger,
        open: options.open,
        close: options.close,
      });

      syncDocumentState();
      return name;
    }

    function isActive(name) {
      return active.has(name);
    }

    function dismissByPolicy(policy, reason, event) {
      var names = stack.slice().reverse();

      names.forEach(function (name) {
        var descriptor = getDescriptor(name);

        if (active.has(name) && descriptor && descriptor[policy] === true) {
          close(name, { reason: reason, event: event, restoreFocus: false });
        }
      });
    }

    function containsTarget(element, target) {
      return Boolean(element && target && typeof element.contains === "function" && element.contains(target));
    }

    function onDocumentPointerDown(event) {
      var name = getTop(function (descriptor) {
        return descriptor.dismissOnOutsidePointer === true;
      });
      var descriptor;
      var boundary;
      var trigger;

      if (!name) {
        return;
      }

      descriptor = getDescriptor(name);
      boundary = descriptor && typeof descriptor.getBoundary === "function"
        ? descriptor.getBoundary()
        : null;
      trigger = descriptor && typeof descriptor.getTrigger === "function"
        ? descriptor.getTrigger()
        : null;

      if (containsTarget(boundary, event.target) || containsTarget(trigger, event.target)) {
        return;
      }

      close(name, { reason: "outside-pointer", event: event, restoreFocus: false });
    }

    document.addEventListener("keydown", function (event) {
      if (event.key === "Escape") {
        closeTop({ event: event });
      }
    });

    document.addEventListener("pointerdown", onDocumentPointerDown, true);

    if (typeof window.addEventListener === "function") {
      window.addEventListener("resize", function (event) {
        dismissByPolicy("dismissOnResize", "resize", event);
      });
      window.addEventListener("scroll", function (event) {
        dismissByPolicy("dismissOnScroll", "scroll", event);
      }, true);
    }

    window.UIOverlayManager = Object.freeze({
      register: register,
      open: open,
      close: close,
      toggle: toggle,
      closeGroup: closeGroup,
      closeAll: closeAll,
      closeTop: closeTop,
      getTop: getTop,
      isActive: isActive,
      getState: getState,
    });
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
