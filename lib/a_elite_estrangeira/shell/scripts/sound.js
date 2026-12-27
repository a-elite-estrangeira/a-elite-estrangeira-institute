try{
(function () {
  "use strict";
  var CONFIG = {"audioMeta":"elite-audio-src","loaderEvents":["pointerdown","keydown","touchstart"],"toggleMeta":"elite-sound-toggle-src","toggleSelector":"[data-sound-toggle]"};
  var loaded = false;
  var loading = false;
  var audioLoaded = false;
  var toggleLoaded = false;
  var nonce = document.currentScript ? document.currentScript.nonce : "";
  function src(name) {
    var meta = document.querySelector('meta[name="' + name + '"]');
    return meta ? meta.getAttribute("content") : null;
  }
  function loadScript(url, done) {
    if (!url) { done(true); return; }
    var script = document.createElement("script");
    script.src = url;
    if (nonce) script.nonce = nonce;
    script.onload = function () { done(true); };
    script.onerror = function () { script.remove(); done(false); };
    document.head.appendChild(script);
  }
  function load() {
    if (loaded || loading) return;
    loading = true;
    var step = audioLoaded
      ? function (done) { done(true); }
      : function (done) { loadScript(src(CONFIG.audioMeta), done); };
    step(function (audioOk) {
      if (audioOk) audioLoaded = true;
      if (!audioOk) {
        loading = false;
        arm();
        return;
      }
      if (toggleLoaded) {
        loading = false;
        loaded = true;
        return;
      }
      loadScript(src(CONFIG.toggleMeta), function (toggleOk) {
        loading = false;
        if (toggleOk) {
          toggleLoaded = true;
          loaded = true;
        } else {
          arm();
        }
      });
    });
  }
  var button = document.querySelector(CONFIG.toggleSelector);
  function arm() {
    CONFIG.loaderEvents.forEach(function (type) {
      window.addEventListener(type, load, { once: true, capture: true, passive: true });
    });
    if (button) {
      button.addEventListener("pointerenter", load, { once: true });
      button.addEventListener("focus", load, { once: true });
    }
  }
  arm();
})();

}catch(e){console.error('elite:Sound_loader',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
