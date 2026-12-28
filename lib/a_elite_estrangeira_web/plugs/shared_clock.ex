defmodule AEliteEstrangeiraWeb.Plugs.SharedClock do
  @moduledoc false

  @behaviour Plug

  import Plug.Conn

  @periods_ms [1_200, 2_400, 4_800, 5_700]
  @scope_selector "main, footer, [data-ask-ai-panel]"
  @host_selector "[data-profile-banner], [data-ask-ai-panel], .footer-brand-mark, .hero-brand-mark"
  @paint_animation_names ~w(profile-outline-travel instituteGlassScan brand-fade-scan)
  @excluded_selector "header, nav, [role=\"banner\"], [role=\"navigation\"], [data-profile-banner], [class*=\"banner\"], [class*=\"navigation\"], [class*=\"pill\"]"
  @meta_name "shared-clock"

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    anchor_ms = System.system_time(:millisecond)

    conn
    |> put_private(:shared_clock_anchor_ms, anchor_ms)
    |> assign(:shared_clock_anchor_ms, anchor_ms)
    |> assign(:shared_clock_meta, meta_content(anchor_ms))
  end

  def periods_ms, do: @periods_ms

  def scope_selector, do: @scope_selector

  def excluded_selector, do: @excluded_selector

  def host_selector, do: @host_selector

  def paint_animation_names, do: @paint_animation_names

  def meta_name, do: @meta_name

  def meta_content(anchor_ms), do: "#{anchor_ms}:#{Enum.join(@periods_ms, ",")}"

  def phase_ms(anchor_ms, now_ms, period_ms)
      when is_integer(period_ms) and period_ms > 0 do
    Integer.mod(now_ms - anchor_ms, period_ms)
  end

  def animation_delay_ms(anchor_ms, now_ms, period_ms) do
    -phase_ms(anchor_ms, now_ms, period_ms)
  end

  @sensor_js ~s"""
  (function () {
    "use strict";
    var meta = document.querySelector('meta[name="#{@meta_name}"]');
    if (!meta || !("IntersectionObserver" in window)) return;
    var parts = (meta.getAttribute("content") || "").split(":");
    var anchor = Number(parts[0]);
    var periods = (parts[1] || "").split(",").map(Number).filter(function (p) { return p > 0; });
    if (!anchor || !periods.length) return;
    var scope = "#{@scope_selector}";
    var excluded = '#{@excluded_selector}';
    var hostSelector = "#{@host_selector}";
    var paintNames = #{inspect(@paint_animation_names)};
    var managed = new WeakMap();
    var managedSet = new Set();
    var rejected = new WeakSet();
    var hosts = new WeakMap();
    var panelObserved = new WeakSet();
    var observer = new IntersectionObserver(onEntries, { root: null, threshold: 0 });
    function periodFor(ms) {
      for (var i = 0; i < periods.length; i++) {
        if (Math.abs(ms - periods[i]) < 1) return periods[i];
      }
      return 0;
    }
    function parseMs(value) {
      value = (value || "").trim();
      if (value.slice(-2) === "ms") return parseFloat(value);
      if (value.slice(-1) === "s") return parseFloat(value) * 1000;
      return 0;
    }
    function register(el) {
      if (managed.has(el) || rejected.has(el) || el.closest(excluded)) return;
      var style = window.getComputedStyle(el);
      if (!style.animationName || style.animationName === "none") { rejected.add(el); return; }
      var names = style.animationName.split(",");
      var durations = style.animationDuration.split(",").map(parseMs);
      var delays = style.animationDelay.split(",");
      var info = { names: names, durations: durations, delays: delays, hit: false };
      for (var i = 0; i < names.length; i++) {
        if (names[i].trim() !== "none" && periodFor(durations[i % durations.length])) info.hit = true;
      }
      if (!info.hit) { rejected.add(el); return; }
      managed.set(el, info);
      managedSet.add(el);
      observer.observe(el);
    }
    function panelClosed(el) {
      var panel = el.closest ? el.closest("[data-ask-ai-panel]") : null;
      return !!(panel && panel.getAttribute("aria-hidden") === "true");
    }
    function setManaged(el, info, active, now) {
      if (active) {
        el.style.animationDelay = info.names.map(function (_name, i) {
          var period = periodFor(info.durations[i % info.durations.length]);
          if (!period) return (info.delays[i % info.delays.length] || "0s").trim();
          var phase = (((now - anchor) % period) + period) % period;
          return -phase + "ms";
        }).join(",");
        el.style.animationPlayState = "running";
      } else {
        el.style.animationPlayState = "paused";
      }
    }
    function applyHost(host, active) {
      var now = Date.now();
      if (host.getAnimations) {
        host.getAnimations({ subtree: true }).forEach(function (anim) {
          if (paintNames.indexOf(anim.animationName) < 0) return;
          var timing = anim.effect && anim.effect.getTiming ? anim.effect.getTiming() : null;
          if (!timing || timing.iterations !== Infinity) return;
          var period = periodFor(Number(timing.duration) || 0);
          if (!period) return;
          if (active) {
            anim.currentTime = (((now - anchor) % period) + period) % period;
            anim.play();
          } else {
            anim.pause();
          }
        });
      }
      if (host.matches("[data-ask-ai-panel]")) {
        managedSet.forEach(function (el) {
          if (!el.isConnected) { managedSet.delete(el); return; }
          if (el.closest("[data-ask-ai-panel]") === host) {
            setManaged(el, managed.get(el), active, now);
          }
        });
      }
    }
    function registerHost(host) {
      if (hosts.has(host)) return;
      hosts.set(host, { intersecting: true });
      observer.observe(host);
      if (host.matches("[data-ask-ai-panel]") && !panelObserved.has(host) && "MutationObserver" in window) {
        panelObserved.add(host);
        new MutationObserver(function () {
          var state = hosts.get(host);
          applyHost(host, !!(state && state.intersecting) && host.getAttribute("aria-hidden") !== "true");
        }).observe(host, { attributes: true, attributeFilter: ["aria-hidden"] });
      }
      if (host.getAttribute("aria-hidden") === "true") applyHost(host, false);
    }
    function scan(root) {
      if (!root || root.nodeType !== 1) return;
      var scopes = [];
      if (root.matches(scope)) scopes.push(root);
      root.querySelectorAll(scope).forEach(function (el) { scopes.push(el); });
      if (!scopes.length && root.closest(scope)) scopes.push(root);
      scopes.forEach(function (el) {
        register(el);
        el.querySelectorAll("*").forEach(register);
      });
      if (root.matches(hostSelector)) registerHost(root);
      root.querySelectorAll(hostSelector).forEach(registerHost);
    }
    function onEntries(entries) {
      var now = Date.now();
      entries.forEach(function (entry) {
        var hostState = hosts.get(entry.target);
        if (hostState) {
          hostState.intersecting = entry.isIntersecting;
          applyHost(entry.target, entry.isIntersecting && entry.target.getAttribute("aria-hidden") !== "true");
        }
        var info = managed.get(entry.target);
        if (!info) return;
        setManaged(entry.target, info, entry.isIntersecting && !panelClosed(entry.target), now);
      });
    }
    function start() {
      scan(document.body || document.documentElement);
      if (!document.body || !("MutationObserver" in window)) return;
      var pending = [];
      var scheduled = false;
      new MutationObserver(function (mutations) {
        mutations.forEach(function (mutation) {
          mutation.addedNodes.forEach(function (node) { pending.push(node); });
        });
        if (scheduled) return;
        scheduled = true;
        window.requestAnimationFrame(function () {
          scheduled = false;
          pending.splice(0).forEach(scan);
        });
      }).observe(document.body, { childList: true, subtree: true });
    }
    if (document.readyState === "loading") {
      document.addEventListener("DOMContentLoaded", start, { once: true });
    } else {
      start();
    }
  })();
  """

  @sensor_data_uri "data:text/javascript;base64," <> Base.encode64(@sensor_js)

  def sensor_js, do: @sensor_js

  def sensor_data_uri, do: @sensor_data_uri
end
