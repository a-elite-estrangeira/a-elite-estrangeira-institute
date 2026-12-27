defmodule AEliteEstrangeiraWeb.DragNotice do
  @moduledoc """
  Drag notice, owned by the server.

  There is no drag-notice-original.js source, normal or minified:
  the served JavaScript is generated here and rendered by the root
  layout as a data URI, the same pattern as RouteState.

  The decision and configuration live in this module: the notice
  markup, the desktop breakpoint, the smoothing and offset of the
  original movement mathematics, the stable delay before the show
  timer starts, the show duration and the icon angle rules. What
  stays in the browser is the minimal physical sensor/actuator:
  pointer coordinates, animation frames and writing the transform.
  It makes no decision of its own and sends nothing to the server.
  """

  @config %{
    "stableDelayMs" => 180,
    "showDurationMs" => 8000,
    "breakpoint" => "(max-width: 1023.98px)",
    "maxWidthPx" => 1023.98,
    "smoothing" => 0.04,
    "yOffsetPx" => 80,
    "angleThresholdDeg" => 0.4,
    "angleOffsetDeg" => 90,
    "heroSelector" => "[data-elite-original-drag-notice]",
    "nodeId" => "elite-original-drag-notice",
    "showClass" => "_show_pnb7e_122",
    "completeAttribute" => "drag-notice-complete",
    "iconSelector" => "._dragNoticeIcon_pnb7e_176 svg",
    "template" => "<div aria-hidden=\"true\" class=\"_dragNotice_pnb7e_108 _desktopOnly_pnb7e_118\">\n<div class=\"_dragNoticeInner_pnb7e_147\">\n<div class=\"_dragNoticeContents_pnb7e_158\">\n<div class=\"_dragNoticeBackground_pnb7e_195\"></div>\n<div class=\"_dragNoticeIcon_pnb7e_176\"><svg width=\"15\" height=\"15\" viewBox=\"0 0 15 15\" fill=\"none\" xmlns=\"http://www.w3.org/2000/svg\">\n<path d=\"M4.98688 10.8194L7.73199 9.57246L10.4771 10.8194L10.5913 10.7052L7.73199 3.78532L4.87267 10.7052L4.98688 10.8194ZM7.73457 14.6259C6.74926 14.6259 5.82288 14.4389 4.95541 14.0649C4.08807 13.691 3.33355 13.1835 2.69186 12.5424C2.05016 11.9014 1.5422 11.1475 1.16798 10.2809C0.793623 9.41431 0.606445 8.48832 0.606445 7.50288C0.606445 6.51757 0.793425 5.59119 1.16738 4.72372C1.54134 3.85638 2.04884 3.10186 2.68988 2.46017C3.33091 1.81847 4.08477 1.31051 4.95145 0.936289C5.81799 0.561933 6.74398 0.374756 7.72942 0.374756C8.71473 0.374756 9.64112 0.561736 10.5086 0.935695C11.3759 1.30965 12.1304 1.81715 12.7721 2.45819C13.4138 3.09922 13.9218 3.85308 14.296 4.71976C14.6704 5.5863 14.8575 6.5123 14.8575 7.49773C14.8575 8.48304 14.6706 9.40942 14.2966 10.2769C13.9226 11.1442 13.4151 11.8987 12.7741 12.5404C12.1331 13.1821 11.3792 13.6901 10.5125 14.0643C9.646 14.4387 8.72001 14.6259 7.73457 14.6259ZM7.73199 13.8341C9.50019 13.8341 10.9979 13.2205 12.225 11.9934C13.4522 10.7662 14.0658 9.2685 14.0658 7.50031C14.0658 5.73211 13.4522 4.23443 12.225 3.00725C10.9979 1.78007 9.50019 1.16648 7.73199 1.16648C5.9638 1.16648 4.46612 1.78007 3.23894 3.00725C2.01176 4.23443 1.39817 5.73211 1.39817 7.50031C1.39817 9.2685 2.01176 10.7662 3.23894 11.9934C4.46612 13.2205 5.9638 13.8341 7.73199 13.8341Z\" fill=\"white\"></path>\n</svg></div>\n<div>\n<div text class=\"_size:headline-12_vpdc6_246 _color:default_vpdc6_328\">Drag to explore, or use the navigation buttons on the left of the screen</div>\n</div>\n</div>\n</div>\n</div>"
  }

  @doc "The configuration the generated script is built from."
  def config, do: @config

  @doc "The notice only exists above the desktop breakpoint."
  def desktop?(width) when is_number(width), do: width > @config["maxWidthPx"]

  @doc "Whether the notice may be created for this document."
  def create?(width, hero_present, already_present)
      when is_number(width) and is_boolean(hero_present) and is_boolean(already_present) do
    desktop?(width) and hero_present and not already_present
  end

  @template ~S"""
/* Original movement mathematics from Fn() in Bmd1bvBo.min.js:
 * x += (mouseX - x) * .04; y += (mouseY + 80 - y) * .04.
 * The original React view shows the notice for 8000ms after introduction;
 * this small host adapter triggers it in the Academy hero, which has no Google intro events.
 */
(() => {
  "use strict";
  const CONFIG = __ELITE_CONFIG__;
  const boot = () => {
    const hero = document.querySelector(CONFIG.heroSelector);
    if (!hero || document.getElementById(CONFIG.nodeId)) return;
    const template = document.createElement("template");
    template.innerHTML = CONFIG.template;
    const node = template.content.firstElementChild;
    node.id = CONFIG.nodeId;
    document.body.appendChild(node);
    const directionIcon = node.querySelector(CONFIG.iconSelector);
    // Only the SVG rotates; notice position, styling, motion and timers stay unchanged.
    let iconOffset = null;
    let lastAngle = null;
    if (directionIcon) directionIcon.style.transformOrigin = "50% 50%";
    const target = {x: innerWidth / 2, y: innerHeight / 2};
    const smooth = {x: target.x, y: target.y};
    let active = false;
    let idleCheck = 0;
    let timer = 0;
    let animation = 0;
    let lastX = null;
    let lastY = null;
    let lastMotion = 0;
    const STABLE_DELAY = CONFIG.stableDelayMs;
    function move(event) {
      if (matchMedia(CONFIG.breakpoint).matches) return;
      if (typeof event.clientX !== "number" || typeof event.clientY !== "number") return;
      // Coordinate key: repeated stationary events do not extend the notice.
      const x = event.clientX;
      const y = event.clientY;
      if (x === lastX && y === lastY) return;
      lastX = x;
      lastY = y;
      target.x = x;
      target.y = y;
      lastMotion = performance.now();
      if (!active) show();
      clearTimeout(idleCheck);
      clearTimeout(timer);
      idleCheck = setTimeout(checkStable, STABLE_DELAY);
    }
    function animate() {
      smooth.x += (target.x + 0 - smooth.x) * CONFIG.smoothing;
      smooth.y += (target.y + CONFIG.yOffsetPx - smooth.y) * CONFIG.smoothing;
      node.style.transform = "translate3d(" + smooth.x + "px, " + smooth.y + "px, 0)";
      if (directionIcon) {
        // Measure the icon's center relative to the notice once. Subsequent
        // frames use the existing smooth coordinates without layout reads.
        if (!iconOffset) {
          const rect = directionIcon.getBoundingClientRect();
          iconOffset = {
            x: rect.left + rect.width / 2 - smooth.x,
            y: rect.top + rect.height / 2 - smooth.y
          };
        }
        const dx = target.x - (smooth.x + iconOffset.x);
        const dy = target.y - (smooth.y + iconOffset.y);
        const degrees = Math.atan2(dy, dx) * 180 / Math.PI + CONFIG.angleOffsetDeg;
        if (lastAngle === null || Math.abs(degrees - lastAngle) > CONFIG.angleThresholdDeg) {
          directionIcon.style.transform = "rotate(" + degrees + "deg)";
          lastAngle = degrees;
        }
      }
      if (active) animation = requestAnimationFrame(animate);
    }
    function finish() {
      if (!active) return;
      active = false;
      clearTimeout(timer);
      clearTimeout(idleCheck);
      node.classList.remove(CONFIG.showClass);
      node.setAttribute("aria-hidden", "true");
      document.body.setAttribute(CONFIG.completeAttribute, "true");
      cancelAnimationFrame(animation);
    }
    function checkStable() {
      idleCheck = 0;
      if (!active || document.hidden) return;
      const elapsed = performance.now() - lastMotion;
      if (elapsed < STABLE_DELAY) {
        idleCheck = setTimeout(checkStable, STABLE_DELAY - elapsed);
        return;
      }
      // Start the full 8-second delay only after the pointer stabilizes.
      timer = setTimeout(finish, CONFIG.showDurationMs);
    }
    function show() {
      if (active || matchMedia(CONFIG.breakpoint).matches) return;
      active = true;
      node.classList.add(CONFIG.showClass);
      node.setAttribute("aria-hidden", "false");
      document.body.removeAttribute(CONFIG.completeAttribute);
      animation = requestAnimationFrame(animate);
    }
    // Capture phase also sees movement over the footer, after refresh.
    addEventListener("pointermove", move, {passive:true, capture:true});
    addEventListener("mousemove", move, {passive:true, capture:true});
    document.addEventListener("visibilitychange", () => {
      if (document.hidden) {
        clearTimeout(idleCheck);
        clearTimeout(timer);
        finish();
      }
    });
  };
  if (document.readyState === "loading")
    document.addEventListener("DOMContentLoaded", boot, {once: true});
  else boot();
})();
"""

  @js String.replace(@template, "__ELITE_CONFIG__", Jason.encode!(@config))
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  @doc "The generated JavaScript for the drag notice."
  def js, do: @js

  @doc "The generated JavaScript as a base64 data URI, ready to serve."
  def data_uri, do: @data_uri
end
