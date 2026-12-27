defmodule AEliteEstrangeiraWeb.NavigationConfig do
  @moduledoc """
  Navigation configuration. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  21-navigation-config.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 21-navigation-config.js */
  (function () {
    "use strict";

    var overrides = [];
    var panels = ["features", "resources", "solutions"];

    function itemKey(link) {
      var panel = link.closest('[id^="radix-_r_o_-content-"]');
      var section = panel ? panel.id.replace("radix-_r_o_-content-", "") : "";
      return section + ":" + (link.dataset.zone || link.getAttribute("href") || "");
    }

    function catalog(root) {
      var icons = new Map();
      root.querySelectorAll("a.navigation-menu_menuSubLink__jde_U").forEach(function (link) {
        var svg = link.querySelector(".navigation-menu_icon__xsndA svg");
        if (svg) icons.set(itemKey(link), svg.cloneNode(true));
      });
      return icons;
    }

    function apply(root) {
      if (!overrides.length) return;
      var icons = catalog(root);

      overrides.forEach(function (override) {
        var link = Array.from(root.querySelectorAll("a.navigation-menu_menuSubLink__jde_U")).find(function (candidate) {
          return itemKey(candidate) === override.itemKey;
        });
        if (!link) return;

        var heading = link.querySelector(".navigation-menu_menuItemHeading__r6JQU");
        var description = link.querySelector(".navigation-menu_menuItemText__l6KEM");
        var iconHost = link.querySelector(".navigation-menu_icon__xsndA");
        var icon = icons.get(override.iconKey);
        if (heading) heading.textContent = override.title;
        if (description) description.textContent = override.description;
        if (iconHost && icon) iconHost.replaceChildren(icon.cloneNode(true));
        link.dataset.feature = override.title;
      });
    }

    function applyEffects(settings) {
      var root = document.documentElement;
      var speed = Math.min(3, Math.max(0.25, Number(settings && settings.triangleSpeed) || 1));
      var enabled = settings && settings.triangleEnabled === true;
      var flashes = enabled && settings && settings.flashesEnabled === true;
      root.dataset.triangleEffect = enabled ? "on" : "off";
      root.dataset.triangleFlashes = flashes ? "on" : "off";
      root.style.setProperty("--triangle-scan-duration", 4.8 / speed + "s");
      root.style.setProperty("--triangle-hover-duration", 2.4 / speed + "s");
      root.style.setProperty("--triangle-flash-duration", 3.2 / speed + "s");
      root.style.setProperty("--triangle-precession-duration", 6.4 / speed + "s");
    }

    function init() {
      if (!panels.some(function (section) { return document.getElementById("radix-_r_o_-content-" + section); })) return;
      fetch("/api/navigation", { cache: "no-store" })
        .then(function (response) { return response.ok ? response.json() : { items: [] }; })
        .then(function (payload) {
          overrides = Array.isArray(payload.items) ? payload.items : [];
          applyEffects(payload.settings || {});
          apply(document);
        })
        .catch(function () {});
    }

    document.readyState === "loading" ? document.addEventListener("DOMContentLoaded", init) : init();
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
