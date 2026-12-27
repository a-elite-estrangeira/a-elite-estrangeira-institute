defmodule AEliteEstrangeiraWeb.IlluminatiWorkspace do
  @moduledoc """
  Illuminati workspace. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  22-illuminati-workspace.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 22-illuminati-workspace.js */
  (function () {
    "use strict";

    if (!document.body || document.body.dataset.page !== "docs") return;

    var session = { authenticated: false, role: "guest", user: null };

    function escapeHtml(value) {
      return String(value == null ? "" : value)
        .replace(/&/g, "&amp;")
        .replace(/</g, "&lt;")
        .replace(/>/g, "&gt;")
        .replace(/"/g, "&quot;")
        .replace(/'/g, "&#39;");
    }

    function scanSvg() {
      return '<svg viewBox="0 0 16 16" width="18" height="18" aria-hidden="true" data-idm-scan-icon="true"><circle cx="8" cy="8" r="5.75" fill="none" stroke="currentColor" stroke-width="1.25" stroke-dasharray="18 8"></circle><circle cx="8" cy="8" r="1.5" fill="currentColor"></circle><path d="M8 1.3v2.1M14.7 8h-2.1M8 14.7v-2.1M1.3 8h2.1" stroke="currentColor" stroke-width="1.1" stroke-linecap="round"></path></svg>';
    }

    function questionSvg() {
      return '<svg viewBox="0 0 16 16" width="16" height="16" aria-hidden="true"><circle cx="8" cy="8" r="6.25" fill="none" stroke="currentColor" stroke-width="1.25"></circle><path d="M6.4 6a1.75 1.75 0 1 1 2.7 1.47C8.4 7.9 8 8.3 8 9" fill="none" stroke="currentColor" stroke-width="1.2" stroke-linecap="round"></path><circle cx="8" cy="11.4" r=".75" fill="currentColor"></circle></svg>';
    }

    function refreshSession() {
      return fetch("/api/session", { cache: "no-store" })
        .then(function (response) { return response.ok ? response.json() : session; })
        .then(function (value) { session = value || session; return session; })
        .catch(function () { return session; });
    }


    function transformHeader() {
      var askButtons = Array.from(document.querySelectorAll('button[aria-label="Ask AI"]'));
      var profile = document.querySelector('[data-geist-menu-button][aria-label="Account options"]');

      Array.from(document.querySelectorAll(".cmdklaunch_launcher__f9k1l")).forEach(function (launcher) {
        // Não use querySelector com classes utilitárias Tailwind que contêm
        // colchetes/dois-pontos sem escaping CSS completo. O seletor anterior
        // virava `.max[640px]:hidden` em runtime e abortava todo o bundle.
        var desktopLabel = Array.from(launcher.children || []).find(function (child) {
          return child.classList && child.classList.contains("max-[640px]:hidden");
        });
        if (desktopLabel) desktopLabel.textContent = "Buscar na Documentação";
        launcher.setAttribute("aria-label", "Buscar na Documentação");
      });

      askButtons.forEach(function (button) {
        if (button.hasAttribute("data-academy-ask-ai")) return;
        button.setAttribute("aria-label", "Novo Scan");
        button.setAttribute("data-idm-new-scan", "");
        button.innerHTML = '<span class="inline-flex items-center justify-center shrink-0">' + scanSvg() + '</span><span class="truncate inline-block px-1.5">Novo Scan</span>';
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

    async function newScan() {
      await refreshSession();

      if (!session.authenticated || session.role !== "administrador") {
        location.href = "/login?returnTo=%2Fdocs";
        return;
      }

      try {
        var selectedResponse = await fetch("/api/illuminati/select-directory", { method: "POST", cache: "no-store" });
        var selected = await selectedResponse.json().catch(function () { return {}; });
        if (!selectedResponse.ok) throw new Error(selected.error || "Não foi possível selecionar a pasta.");
        if (!selected.path) return;

        var ingestResponse = await fetch("/api/illuminati/ingest", {
          method: "POST",
          headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ path: selected.path, mode: "directory" })
        });
        var result = await ingestResponse.json().catch(function () { return {}; });
        if (!ingestResponse.ok) throw new Error(result.error || "A ingestão não foi iniciada.");

        document.dispatchEvent(new CustomEvent("illuminati:scan-started", {
          detail: { sourceId: result.sourceId || null, pathMasked: true }
        }));
      } catch (error) {
        window.alert(escapeHtml(error && error.message ? error.message : "Falha ao iniciar o scan."));
      }
    }

    async function invokePet() {
      try {
        var response = await fetch("/api/pet/open", { method: "POST", cache: "no-store" });
        var result = await response.json().catch(function () { return {}; });
        if (!response.ok) throw new Error(result.error || "Não foi possível invocar o pet.");
      } catch (error) {
        window.alert(escapeHtml(error && error.message ? error.message : "Falha ao invocar o pet."));
      }
    }

    document.addEventListener("click", function (event) {
      var scan = event.target && event.target.closest && event.target.closest("[data-idm-new-scan]");
      var pet = event.target && event.target.closest && event.target.closest('a[href="/docs/agent-resources/skills"]');

      if (scan) {
        event.preventDefault();
        newScan();
        return;
      }

      if (pet) {
        event.preventDefault();
        invokePet();
      }
    });

    document.addEventListener("docs:content-updated", function () {
      var wrapper = document.querySelector("main.layout-module__FPY_ma__main > .layout-module__FPY_ma__wrapper");
      applyRuntimeLabels(wrapper || document);
    });

    function refreshSessionAfterChromeReady() {
      if (!document.body || document.body.dataset.page !== "docs") return;
      if (
        document.documentElement.classList.contains("site-booting") ||
        document.body.hasAttribute("data-docs-chrome-loading")
      ) {
        window.addEventListener("docs:sidebar-ready", function () {
          refreshSession();
        }, { once: true });
        return;
      }
      refreshSession();
    }

    // A transformação visual do header é síncrona e acontece antes do skeleton,
    // para Search/Novo Scan/Conta entrarem no mesmo primeiro paint. A leitura de
    // sessão, que é trabalho de rede, fica fora da janela crítica de boot.
    applyRuntimeLabels(document);
    refreshSessionAfterChromeReady();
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
