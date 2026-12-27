try{
(function () {
  var loadingAttribute = "data-button-loading";
  var eligibleLinkSelector = 'a[data-geist-button][href], #profile-menu a[role="menuitem"][href]';
  var loadingElements = new Set();

  function shouldSkip(element) {
    if (!element || element.getAttribute(loadingAttribute) === "true") {
      return true;
    }

    if (
      element.matches(
        '[aria-haspopup="true"], [aria-label="Ask AI"], [data-mobile-header-menu-close], [data-mobile-menu-trigger], [data-no-button-spinner]'
      ) ||
      element.closest("[data-ask-ai-panel], [data-theme-switcher], #mobile-menu-toggle")
    ) {
      return true;
    }

    if (element.tagName === "A") {
      var href = element.getAttribute("href") || "";
      if (!href || href === "#" || element.target === "_blank" || href.startsWith("mailto:") || href.startsWith("tel:")) {
        return true;
      }
    }

    return element.disabled || element.getAttribute("aria-disabled") === "true";
  }

  function restoreButton(element) {
    loadingElements.delete(element);
    var spinner = element.querySelector("[data-button-spinner]");
    element.removeAttribute(loadingAttribute);
    element.removeAttribute("aria-busy");

    if (element.dataset.buttonWasDisabled !== "true" && "disabled" in element) {
      element.disabled = false;
    }

    delete element.dataset.buttonWasDisabled;
    if (spinner) {
      spinner.remove();
    }
  }

  function setButtonLoading(element) {
    if (shouldSkip(element)) {
      return false;
    }

    var spinner = document.createElement("span");
    spinner.setAttribute("data-button-spinner", "");
    spinner.setAttribute("aria-hidden", "true");

    element.dataset.buttonWasDisabled = String(Boolean(element.disabled));
    element.setAttribute(loadingAttribute, "true");
    element.setAttribute("aria-busy", "true");
    element.appendChild(spinner);

    if ("disabled" in element) {
      element.disabled = true;
    }

    loadingElements.add(element);

    return true;
  }

  function restoreLoadingButtons() {
    Array.from(loadingElements).forEach(function (element) {
      if (document.documentElement.contains(element)) {
        restoreButton(element);
      } else {
        loadingElements.delete(element);
      }
    });
  }

  window.addEventListener("pageshow", restoreLoadingButtons);
  window.addEventListener("hashchange", restoreLoadingButtons);

  document.addEventListener("submit", function (event) {
    var submitter = event.submitter;
    if (submitter && submitter.matches('button[type="submit"], input[type="submit"]')) {
      setButtonLoading(submitter);
    }
  });

  document.addEventListener("click", function (event) {
    if (event.defaultPrevented || event.button !== 0 || event.metaKey || event.ctrlKey || event.shiftKey || event.altKey) {
      return;
    }

    var link = event.target.closest(eligibleLinkSelector);
    if (!link || shouldSkip(link)) {
      return;
    }

    var destination = new URL(link.href, window.location.href);
    if (destination.origin !== window.location.origin) {
      return;
    }

    event.preventDefault();
    if (!setButtonLoading(link)) {
      return;
    }

    window.requestAnimationFrame(function () {
      window.requestAnimationFrame(function () {
        window.location.assign(destination.href);
      });
    });
  });
})();


}catch(e){console.error('elite:ButtonLoading',e)}
});
;
document.addEventListener('DOMContentLoaded',function(){
