defmodule AEliteEstrangeiraWeb.SiteFooter do

  @raw ~S"""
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

  @js String.replace(@raw, "\r\n", "\n")
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  def js, do: @js

  def data_uri, do: @data_uri
end
