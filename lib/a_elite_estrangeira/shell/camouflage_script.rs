pub(crate) const CAMOUFLAGE_JS: &str = r#"(function () {
  'use strict';
  if (window.__camouflageInstalled) return;
  window.__camouflageInstalled = true;
  var CSS = [
    'html.institute-dark-bg{color-scheme:dark!important;--bg-primary:var(--black,#000)!important;--bg-secondary:var(--black,#000)!important;--chat-background:var(--bg-secondary)!important;--background:var(--bg-primary)!important;--bg:var(--bg-primary)!important;--background-primary:var(--bg-primary)!important;--background-secondary:var(--bg-secondary)!important;--color-background:var(--bg-primary)!important;--sidebar:var(--bg-primary)!important;--sidebar-background:var(--bg-primary)!important;--surface:var(--ai-gray-1000,#28292b)!important;--card:var(--ai-gray-1000,#28292b)!important;--popover:var(--ai-gray-1000,#28292b)!important;--panel:var(--ai-gray-1000,#28292b)!important}',
    'html.institute-dark-bg body{background-color:var(--bg-primary);color:var(--text-primary,#fff)}',
    'html.institute-dark-bg .bg-bg-primary,html.institute-dark-bg .bg-bg-primary\\/60,html.institute-dark-bg .bg-bg-secondary{background-color:var(--bg-primary)}',
    'html.institute-dark-bg input:not(.bg-transparent),html.institute-dark-bg textarea:not(.bg-transparent),html.institute-dark-bg select,html.institute-dark-bg option,html.institute-dark-bg optgroup{background-color:var(--fill-primary,oklch(2.7% 0 0));border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg input::placeholder,html.institute-dark-bg textarea::placeholder{color:var(--text-tertiary,oklch(62.3% 0 0))}',
    'html.institute-dark-bg dialog:not(.bg-fill-dialog):not(.bg-fill-blur-thick),html.institute-dark-bg [role="dialog"]:not(.bg-fill-dialog):not(.bg-fill-blur-thick),html.institute-dark-bg [role="alertdialog"]:not(.bg-fill-dialog):not(.bg-fill-blur-thick){background:linear-gradient(105deg,oklch(100% 0 0/.09),oklch(100% 0 0/.03) 38%,oklch(100% 0 0/.015) 50%,oklch(100% 0 0/.08) 92%);backdrop-filter:blur(14px) saturate(1.25);-webkit-backdrop-filter:blur(14px) saturate(1.25);border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg [class*="bubble" i]:not(.bg-chat-user-bubble),html.institute-dark-bg [data-testid*="bubble" i]:not(.bg-chat-user-bubble){background-color:var(--hatch-agent-bubble-bg,oklch(2.7% 0 0));border-color:var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg menu:not(.bg-fill-blur-thick),html.institute-dark-bg [role="menu"]:not(.bg-fill-blur-thick),html.institute-dark-bg [role="menubar"]:not(.bg-fill-blur-thick),html.institute-dark-bg [role="listbox"]:not(.bg-fill-blur-thick),html.institute-dark-bg [popover]:not(.bg-fill-blur-thick),html.institute-dark-bg [class*="popover" i]:not(.bg-fill-blur-thick){background:linear-gradient(105deg,oklch(100% 0 0/.09),oklch(100% 0 0/.03) 38%,oklch(100% 0 0/.015) 50%,oklch(100% 0 0/.08) 92%);backdrop-filter:blur(14px) saturate(1.25);-webkit-backdrop-filter:blur(14px) saturate(1.25);border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}',
    'html.institute-dark-bg [role="tooltip"]:not(.bg-fill-blur-thick):not(.bg-fill-primary),html.institute-dark-bg [class*="tooltip" i]:not(.bg-fill-blur-thick):not(.bg-fill-primary){background-color:var(--fill-primary,oklch(2.7% 0 0));border:1px solid var(--fill-divider,oklch(30.1% 0 0));color:var(--text-primary,#fff)}'
  ].join('\n');
  var applying = false;
  var scheduled = false;
  var lastSig = '';
  function labelIcons() {
    document.querySelectorAll('[aria-label]').forEach(function (el) {
      var label = (el.getAttribute('aria-label') || '').trim();
      if (!label) return;
      if (el.getAttribute('data-icon-label') === label && el.getAttribute('title')) return;
      var rect = el.getBoundingClientRect();
      if (rect.x > 120 || rect.width <= 0 || rect.width > 120) return;
      if (!el.getAttribute('title')) el.setAttribute('title', label);
      if (el.getAttribute('data-icon-label') !== label) el.setAttribute('data-icon-label', label);
    });
  }
  function ensure() {
    var root = document.documentElement;
    if (!root) return;
    if (!root.classList.contains('institute-dark-bg')) root.classList.add('institute-dark-bg');
    if (!root.classList.contains('dark')) root.classList.add('dark');
    var style = document.getElementById('institute-dark-bg-style');
    if (!style) {
      style = document.createElement('style');
      style.id = 'institute-dark-bg-style';
    }
    if (style.textContent !== CSS) style.textContent = CSS;
    if (!style.isConnected) (document.head || root).appendChild(style);
    var sig = document.querySelectorAll('[aria-label]').length + '|' +
      window.innerWidth + 'x' + window.innerHeight;
    if (sig === lastSig) return;
    lastSig = sig;
    labelIcons();
  }
  function run() {
    scheduled = false;
    if (applying) return;
    applying = true;
    try { ensure(); } catch (e) {}
    applying = false;
  }
  function schedule() {
    if (applying || scheduled) return;
    scheduled = true;
    requestAnimationFrame(run);
  }
  run(); setInterval(run, 1000);
  document.addEventListener('DOMContentLoaded', schedule);
  new MutationObserver(function (mutations) {
    if (applying) return;
    for (var i = 0; i < mutations.length; i++) {
      var m = mutations[i];
      if (m.type === 'attributes') {
        var el = m.target;
        if (m.attributeName === 'class' && el === document.documentElement && el.classList.contains('institute-dark-bg') && el.classList.contains('dark')) continue;
        if ((m.attributeName === 'title' || m.attributeName === 'aria-label') && el.getAttribute && el.getAttribute('data-icon-label') === (el.getAttribute('aria-label') || '').trim() && el.getAttribute('title')) continue;
        schedule();
        return;
      }
      if (m.type === 'childList' && (m.addedNodes.length || m.removedNodes.length)) {
        schedule();
        return;
      }
    }
  }).observe(document.documentElement, { childList: true, subtree: true, attributes: true, attributeFilter: ['class', 'aria-label', 'title'] });
})();"#;
