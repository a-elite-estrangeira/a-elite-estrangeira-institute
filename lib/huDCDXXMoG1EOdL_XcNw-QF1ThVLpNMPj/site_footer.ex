defmodule AEliteEstrangeiraWeb.SiteFooter do
  @moduledoc """
  Footer interactions. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  05-footer.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 05-footer.js */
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
        window.setTimeout(function () {
          status.setAttribute("data-status-phase", "ready");
          statusDot.setAttribute("data-testid", "footer/status/success");
          statusText.textContent = "Todos os sistemas normais.";
        }, 900);
      }
    }

    if (document.readyState === "loading") {
      document.addEventListener("DOMContentLoaded", initFooterInteractions);
    } else {
      initFooterInteractions();
    }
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
