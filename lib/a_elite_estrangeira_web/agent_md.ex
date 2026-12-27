defmodule AEliteEstrangeiraWeb.AgentMd do

  @js ~S"""
(function () {
  "use strict";
  function urlDaRota(route) {
    var p = route.path || "/";
    if (p === "/") return "/index.md";
    if (/\.html$/.test(p)) return p.replace(/\.html$/, ".md");
    return p + ".md";
  }
  function urlAtual(btn) {
    var fixa = btn.getAttribute("data-agent-md");
    if (fixa) return fixa;
    try {
      var id = (history.state || {}).eliteRoute;
      var rotas = (window.ELITE_SPA_STATE || {}).routes || [];
      for (var i = 0; i < rotas.length; i++) if (rotas[i].id === id) return urlDaRota(rotas[i]);
    } catch (e) {}
    return "/index.md";
  }
  document.addEventListener("click", function (e) {
    var btn = e.target && e.target.closest ? e.target.closest("[data-footer-agent-icon]") : null;
    if (!btn) return;
    e.preventDefault();
    window.open(urlAtual(btn), "_blank", "noopener");
  });
})();

(function(){function panelMode(t,c){var p=t&&t.closest?t.closest('[data-ask-ai-panel]'):null;if(p)return p.classList.contains(c);var q=document.querySelector('[data-ask-ai-panel]');return !!(q&&q.classList.contains(c));}function cookieMode(t){return panelMode(t,'elite-cookie-mode');}function telegramMode(t){return panelMode(t,'elite-telegram-mode');}function bind(){var t=document.querySelector('#ask-ai-question');if(!t||t.dataset.cloneReady)return;t.dataset.cloneReady='true';var f=t.closest('form');function send(e){if(cookieMode(t))return;var v=t.value.trim();if(!v)return;window.__askAiLastSent={v:v,t:Date.now()};if(window.ipc)window.ipc.postMessage((telegramMode(t)?'telegram_send\n':'monitor_send\n')+v);setTimeout(function(){Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(t,'');t.dispatchEvent(new Event('input',{bubbles:true}));},0);}if(f)f.addEventListener('submit',send);}new MutationObserver(bind).observe(document.body,{childList:true,subtree:true});bind();})();

(function(){function panelMode(t,c){var p=t&&t.closest?t.closest('[data-ask-ai-panel]'):null;if(p)return p.classList.contains(c);var q=document.querySelector('[data-ask-ai-panel]');return !!(q&&q.classList.contains(c));}function cookieMode(t){return panelMode(t,'elite-cookie-mode');}function telegramMode(t){return panelMode(t,'elite-telegram-mode');}function bind(){var t=document.querySelector('#ask-ai-question');if(!t||t.dataset.mirrorReady)return;t.dataset.mirrorReady='true';t.addEventListener('input',function(){if(cookieMode(t))return;if(window.__eliteCloneApplying)return;var ls=window.__askAiLastSent;if(t.value&&!(ls&&t.value.trim()===ls.v&&Date.now()-ls.t<300000))window.__askAiLastSent=null;if(window.ipc)window.ipc.postMessage((telegramMode(t)?'telegram_type\n':'monitor_type\n')+t.value);});function applyType(v){var ls=window.__askAiLastSent;if(ls&&String(v).trim()===ls.v&&Date.now()-ls.t<300000)return;if(t.value!==v){window.__eliteCloneApplying=true;Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(t,v);t.dispatchEvent(new Event('input',{bubbles:true}));window.__eliteCloneApplying=false;}}window.__askAiType=function(v){if(cookieMode(t)||telegramMode(t))return;applyType(v);};window.__askAiTelegramType=function(v){if(cookieMode(t)||!telegramMode(t))return;applyType(v);};}new MutationObserver(bind).observe(document.body,{childList:true,subtree:true});bind();})();
(function(){var origFetch=window.fetch;var pending=null;var pendingTarget=null;function telegramActive(){var p=document.querySelector('[data-ask-ai-panel]');return !!(p&&p.classList.contains('elite-telegram-mode'));}window.fetch=function(url,opts){if(String(url).indexOf('/api/ask-ai')!==-1){var body='';try{body=String((opts&&opts.body)||'');}catch(e){}if(body.indexOf('"mode":"')!==-1)return origFetch.apply(this,arguments);pendingTarget=telegramActive()?'telegram':'muse';return new Promise(function(resolve){pending=resolve;});}return origFetch.apply(this,arguments);};function resolvePending(target,text){if(!pending||pendingTarget!==target)return false;var r=pending;pending=null;pendingTarget=null;r({ok:true,json:function(){return Promise.resolve({content:text});}});return true;}var inner=null;var monitorResponse={configurable:true,get:function(){return function(text){if(!resolvePending('muse',text)&&window.__askAiAppendAssistant)window.__askAiAppendAssistant(text);if(inner)inner(text);};},set:function(fn){inner=fn;}};Object.defineProperty(window,'__instituteMonitorResponse',monitorResponse);Object.defineProperty(window,'__museMonitorResponse',monitorResponse);function telegramResponse(text){if(resolvePending('telegram',text))return;if(telegramActive()&&window.__askAiAppendAssistant)window.__askAiAppendAssistant(text);}window.__instituteTelegramResponse=telegramResponse;window.__telegramResponse=telegramResponse;})();
(function(){function sync(){var p=document.querySelector('[data-ask-ai-panel]');if(!p)return;var open=p.getAttribute('aria-hidden')==='false';var lt=document.querySelector('[data-logo-text]');if(lt)lt.toggleAttribute('hidden',open);try{if(window.__askAiRestored)localStorage.setItem('ask-ai-open',open?'1':'0');}catch(e){}var log=p.querySelector('[role="log"]');var has=log&&log.textContent.trim().length>0;var modes=document.querySelector('#ask-ai-modes');if(modes){var wrap=modes;for(var i=0;i<4&&wrap.parentElement&&!wrap.parentElement.querySelector('#ask-ai-question');i++)wrap=wrap.parentElement;var d=has?'none':'';if(wrap.style.display!==d)wrap.style.display=d;}}new MutationObserver(sync).observe(document.documentElement,{subtree:true,attributes:true,childList:true});setTimeout(function(){window.__askAiRestored=true;try{if(localStorage.getItem('ask-ai-open')==='1'){var p=document.querySelector('[data-ask-ai-panel]');if(p&&p.getAttribute('aria-hidden')!=='false'){var b=document.querySelector('button[aria-label="Ask AI"]');if(b)b.click();}}}catch(e){}sync();},800);})();

(function(){function fix(){var p=document.querySelector('[data-ask-ai-panel]');if(!p)return;var cookieMode=p.classList.contains('elite-cookie-mode');var t=p.querySelector('#ask-ai-question')||p.querySelector('textarea');if(t){t.removeAttribute('maxlength');if(t.disabled)t.disabled=false;if(t.style.display)t.style.display='';}p.querySelectorAll('[aria-live="polite"]').forEach(function(c){c.remove();});if(t){var a=t.parentElement;while(a&&a!==p){if(a.style&&a.style.display==='none')a.style.display='';a=a.parentElement;}var ls=window.__askAiLastSent;if(!cookieMode&&ls&&t.value.trim()===ls.v&&Date.now()-ls.t<300000){Object.getOwnPropertyDescriptor(HTMLTextAreaElement.prototype,'value').set.call(t,'');t.dispatchEvent(new Event('input',{bubbles:true}));}}var b=p.querySelector('button[aria-label="Submit"]');if(b){if(b.style.display)b.style.display='';if(b.style.opacity!=='1')b.style.opacity='1';}}new MutationObserver(fix).observe(document.body,{childList:true,subtree:true,attributes:true,attributeFilter:['class','placeholder','maxlength']});fix();})();
"""

  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  def js, do: @js

  def data_uri, do: @data_uri
end