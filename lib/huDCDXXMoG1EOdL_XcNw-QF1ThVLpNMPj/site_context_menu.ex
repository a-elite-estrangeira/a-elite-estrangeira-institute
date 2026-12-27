defmodule AEliteEstrangeiraWeb.SiteContextMenu do
  @moduledoc """
  Context menu anchor resolution. Server-owned: there is no JavaScript source file for
  this script. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as RouteState and AgentMd.

  The script below is the byte-equivalent (LF-normalized) section
  03-context-menu-anchor.js, formerly extracted from the site bundle. The root
  layout loads UiOverlayManager before this module, so
  window.UIOverlayManager is already defined when this section
  captures and registers with it.
  """

  @raw ~S"""
  /* 03-context-menu-anchor.js */
  (function () {
    "use strict";

    if (window.ContextMenuAnchor) return;

    function numeric(value, fallback) {
      var number = Number(value);
      return Number.isFinite(number) ? number : fallback;
    }

    function clamp(value, min, max) {
      return Math.max(min, Math.min(value, Math.max(min, max)));
    }

    function connected(node) {
      return Boolean(node && node.nodeType === 1 && node.isConnected);
    }

    function resolveTarget(anchor) {
      var target;
      if (!anchor) return null;

      target = connected(anchor.target) ? anchor.target : null;
      if (!target && typeof anchor.resolveTarget === "function") {
        try {
          target = anchor.resolveTarget() || null;
        } catch (error) {
          target = null;
        }
      }
      if (!target && anchor.selector) {
        try {
          target = document.querySelector(anchor.selector);
        } catch (error) {
          target = null;
        }
      }
      if (!connected(target)) return null;
      anchor.target = target;
      return target;
    }

    function capture(target, clientX, clientY, options) {
      var opts = options || {};
      var rect = connected(target) ? target.getBoundingClientRect() : null;
      var fallbackX = numeric(clientX, rect ? rect.left : 8);
      var fallbackY = numeric(clientY, rect ? rect.top : 8);
      var offsetX = rect ? fallbackX - rect.left : 0;
      var offsetY = rect ? fallbackY - rect.top : 0;

      if (rect && opts.clampOffset !== false) {
        offsetX = clamp(offsetX, 0, rect.width);
        offsetY = clamp(offsetY, 0, rect.height);
      }

      return {
        target: connected(target) ? target : null,
        selector: typeof opts.selector === "string" ? opts.selector : "",
        resolveTarget: typeof opts.resolveTarget === "function" ? opts.resolveTarget : null,
        offsetX: offsetX,
        offsetY: offsetY,
        fallbackX: fallbackX,
        fallbackY: fallbackY,
        clampOffset: opts.clampOffset !== false,
        allowFallback: opts.allowFallback === true,
      };
    }

    function resolve(anchor) {
      var target = resolveTarget(anchor);
      var rect;
      var offsetX;
      var offsetY;

      if (!target) {
        if (!anchor || anchor.allowFallback !== true) return null;
        return {
          x: numeric(anchor.fallbackX, 8),
          y: numeric(anchor.fallbackY, 8),
          target: null,
          rect: null,
          fallback: true,
        };
      }

      rect = target.getBoundingClientRect();
      offsetX = numeric(anchor.offsetX, 0);
      offsetY = numeric(anchor.offsetY, 0);
      if (anchor.clampOffset !== false) {
        offsetX = clamp(offsetX, 0, rect.width);
        offsetY = clamp(offsetY, 0, rect.height);
      }

      return {
        x: rect.left + offsetX,
        y: rect.top + offsetY,
        target: target,
        rect: rect,
        fallback: false,
      };
    }

    function getTarget(anchor) {
      return resolveTarget(anchor);
    }

    window.ContextMenuAnchor = Object.freeze({
      capture: capture,
      resolve: resolve,
      getTarget: getTarget,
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
