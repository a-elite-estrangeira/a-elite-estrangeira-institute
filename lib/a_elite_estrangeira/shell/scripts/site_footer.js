try{
(function () {
  function initFooterInteractions() {
    var footerMark = document.querySelector("[data-footer-back-to-top]");
    var status = document.querySelector('[data-testid="footer/status"]');
    var statusDot = status && status.querySelector("[data-footer-status-dot]");
    var statusText = status && status.querySelector("[data-footer-status-text]");

    if (footerMark) {
      footerMark.addEventListener("click", function (event) {
        event.preventDefault();
        window.scrollTo({ top: 0, left: 0, behavior: "smooth" });
      });
    }

    if (status && statusDot && statusText) {
      var markReady = function () {
        status.setAttribute("data-status-phase", "ready");
        statusDot.setAttribute("data-testid", "footer/status/success");
        statusText.textContent = "All systems normal.";
      };
      if (document.documentElement.classList.contains("site-ready")) {
        markReady();
      } else {
        window.addEventListener("site:ready", markReady, { once: true });
      }
    }
  }

  if (document.readyState === "loading") {
    document.addEventListener("DOMContentLoaded", initFooterInteractions);
  } else {
    initFooterInteractions();
  }
})();


}catch(e){console.error('elite:SiteFooter',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
