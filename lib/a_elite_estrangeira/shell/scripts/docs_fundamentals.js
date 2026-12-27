try{
(function () {
  "use strict";

  if (!document.body || document.body.dataset.page !== "docs") return;

  function questionSvg() {
    return '<svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><circle cx="8" cy="8" r="6.25" fill="none" stroke="currentColor" stroke-width="1.25"></circle><path d="M6.4 6a1.75 1.75 0 1 1 2.7 1.47C8.4 7.9 8 8.3 8 9" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"></path><circle cx="8" cy="11.4" r=".75" fill="currentColor"></circle></svg>';
  }

  function transformHeader() {
    var profile = document.querySelector('[data-geist-menu-button][aria-label="Account options"]');

    Array.from(document.querySelectorAll(".cmdklaunch_launcher__f9k1l")).forEach(function (launcher) {
      var desktopLabel = Array.from(launcher.children || []).find(function (child) {
        return child.classList && child.classList.contains("max-[640px]:hidden");
      });
      if (desktopLabel) desktopLabel.textContent = "Buscar na Documentação";
      launcher.setAttribute("aria-label", "Buscar na Documentação");
    });

    if (profile && !profile.hasAttribute("data-idm-account-help")) {
      profile.setAttribute("data-idm-account-help", "");
      profile.title = "Conta e acesso";
      profile.innerHTML = '<span class="inline-flex items-center justify-center shrink-0">' + questionSvg() + '</span>';
    }
  }

  function applyRuntimeLabels(_root) {
    transformHeader();
  }

  document.addEventListener("docs:content-updated", function () {
    var wrapper = document.querySelector("main.layout-module__FPY_ma__main > .layout-module__FPY_ma__wrapper");
    applyRuntimeLabels(wrapper || document);
  });

  applyRuntimeLabels(document);
})();


}catch(e){console.error('elite:IlluminatiLvtWorkspace',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
