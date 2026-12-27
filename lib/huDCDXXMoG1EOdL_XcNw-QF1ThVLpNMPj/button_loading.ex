defmodule AEliteEstrangeiraWeb.ButtonLoading do
  @moduledoc """
  Button loading state. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  04-button-loading.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 04-button-loading.js */
  (function () {
    var loadingAttribute = "data-button-loading";
    var eligibleLinkSelector = 'a[data-geist-button][href], #profile-menu a[role="menuitem"][href]';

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

      window.setTimeout(function () {
        if (document.documentElement.contains(element)) {
          restoreButton(element);
        }
      }, 8000);

      return true;
    }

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

      window.setTimeout(function () {
        window.location.assign(destination.href);
      }, 180);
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
