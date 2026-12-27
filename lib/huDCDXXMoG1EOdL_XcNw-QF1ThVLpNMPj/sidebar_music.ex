defmodule AEliteEstrangeiraWeb.SidebarMusic do
  @moduledoc """
  Sidebar music player. Server-owned: there is no JavaScript source file for
  this script, normal or minified. The served JavaScript is
  generated here and rendered by the root layout as a data URI,
  the same pattern as SiteTheme and SiteMenus.

  The script below is the byte-equivalent (LF-normalized) section
  23-sidebar-music.js extracted from the former 71V site bundle. The root
  layout loads the extracted sections in their original bundle
  order at the former bundle position, before SiteTheme,
  SiteContextMenu, SiteSearch and SiteMenus.
  """

  @raw ~S"""
  /* 23-sidebar-music.js */
  (function () {
    "use strict";

    if (!document.body || document.body.dataset.page !== "docs") return;

    var TRACK = {
      videoId: "3DuRjy2UGCg",
      title: "DJ Mark Farina - Mushroom Jazz 2 (Downtempo, Trip Hop) (1998)",
      author: "DJ Mark Farina",
      url: "https://youtu.be/3DuRjy2UGCg?si=VRaJZFCQIpyivhpG",
      thumbnail: "https://i.ytimg.com/vi/3DuRjy2UGCg/hqdefault.jpg",
      thumbnailFallback: "https://img.youtube.com/vi/3DuRjy2UGCg/0.jpg"
    };

    var mountedRoot = null;
    var runtimeEventsBound = false;
    var lastState = { playing: false, ready: false, audible: false, coverReady: false, lifecycle: "cold", error: null };

    function log() {
      // O player normal é silencioso no console. O diagnóstico detalhado do YouTube
      // é habilitado explicitamente por DEBUG-PET-MUSIC.cmd no processo principal.
    }

    function apiJson(url, options) {
      return fetch(url, options).then(function (response) {
        return response.json().catch(function () { return {}; }).then(function (payload) {
          if (!response.ok) throw new Error(payload.error || "Falha no player musical.");
          return payload;
        });
      });
    }

    function ensureStyles() {
      if (document.getElementById("aelite-sidebar-music-style")) return;
      var style = document.createElement("style");
      style.id = "aelite-sidebar-music-style";
      style.textContent = "" +
        '[data-aelite-sidebar-music]{margin:10px 8px 14px;padding:10px;border:1px solid var(--ds-gray-alpha-400,rgba(255,255,255,.14));border-radius:12px;background:var(--ds-background-100,#0b0b0b);box-shadow:0 8px 24px rgba(0,0,0,.12)}' +
        '[data-aelite-sidebar-music] .asm-frame{position:relative;width:100%;aspect-ratio:16/9;overflow:hidden;border-radius:9px;background:#000;box-shadow:inset 0 0 0 1px rgba(255,255,255,.06)}' +
        '[data-aelite-sidebar-music] .asm-cover{display:block;width:100%;height:100%;object-fit:cover;background:#000}' +
        '[data-aelite-sidebar-music] .asm-cover-shade{position:absolute;inset:0;background:linear-gradient(to top,rgba(0,0,0,.22),transparent 48%);pointer-events:none}' +
        '[data-aelite-sidebar-music] .asm-cover-button{position:absolute;left:50%;top:50%;width:42px;height:42px;display:grid;place-items:center;transform:translate(-50%,-50%);border:1px solid rgba(255,255,255,.22);border-radius:50%;background:rgba(8,8,8,.72);color:#fff;cursor:pointer;box-shadow:0 6px 18px rgba(0,0,0,.35);backdrop-filter:blur(8px)}' +
        '[data-aelite-sidebar-music] .asm-cover-button:hover{background:rgba(20,20,20,.9)}' +
        '[data-aelite-sidebar-music] .asm-cover-button svg{width:17px;height:17px;fill:currentColor}' +
        '[data-aelite-sidebar-music][data-playing="true"] .asm-cover-button{background:rgba(13,43,66,.9);border-color:#335b78;color:#dcefff}' +
        '[data-aelite-sidebar-music] .asm-frame-label{position:absolute;left:8px;bottom:7px;max-width:calc(100% - 16px);padding:3px 6px;border-radius:999px;background:rgba(0,0,0,.64);color:rgba(255,255,255,.9);font-size:9px;line-height:12px;white-space:nowrap;overflow:hidden;text-overflow:ellipsis;pointer-events:none}' +
        '[data-aelite-sidebar-music] .asm-meta{display:grid;grid-template-columns:minmax(0,1fr) 30px;gap:9px;align-items:center;padding-top:9px}' +
        '[data-aelite-sidebar-music] .asm-copy{min-width:0}' +
        '[data-aelite-sidebar-music] .asm-title{display:block;color:var(--ds-gray-1000,#fff);font-size:12px;line-height:16px;font-weight:600;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' +
        '[data-aelite-sidebar-music] .asm-link{display:block;margin-top:2px;color:var(--ds-gray-700,#999);font-size:10px;line-height:14px;text-decoration:none;white-space:nowrap;overflow:hidden;text-overflow:ellipsis}' +
        '[data-aelite-sidebar-music] .asm-link:hover{color:var(--ds-gray-1000,#fff);text-decoration:underline}' +
        '[data-aelite-sidebar-music] .asm-toggle{width:30px;height:30px;display:grid;place-items:center;padding:0;border:1px solid var(--ds-gray-alpha-400,rgba(255,255,255,.18));border-radius:50%;background:var(--ds-background-200,#171717);color:var(--ds-gray-1000,#fff);cursor:pointer;transition:background .14s ease,border-color .14s ease,transform .14s ease}' +
        '[data-aelite-sidebar-music] .asm-toggle:hover{background:var(--ds-gray-alpha-200,rgba(255,255,255,.08));border-color:var(--ds-gray-alpha-500,rgba(255,255,255,.28));transform:scale(1.03)}' +
        '[data-aelite-sidebar-music] .asm-toggle:disabled{opacity:.48;cursor:wait;transform:none}' +
        '[data-aelite-sidebar-music] .asm-toggle svg{width:14px;height:14px;fill:currentColor}' +
        '[data-aelite-sidebar-music][data-playing="true"] .asm-toggle{background:#0d2b42;border-color:#335b78;color:#dcefff}' +
        '[data-aelite-sidebar-music] .asm-status{grid-column:1/-1;min-height:14px;color:var(--ds-gray-700,#999);font-size:10px;line-height:14px}' +
        '[data-aelite-sidebar-music][data-error="true"] .asm-status{color:#e5484d}';
      document.head.appendChild(style);
    }

    function playIcon() {
      return '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M4.75 2.92a.75.75 0 0 1 1.14-.64l7.25 4.58a.75.75 0 0 1 0 1.28l-7.25 4.58a.75.75 0 0 1-1.14-.64V2.92Z"></path></svg>';
    }

    function pauseIcon() {
      return '<svg viewBox="0 0 16 16" aria-hidden="true"><path d="M4 2.75A.75.75 0 0 1 4.75 2h1.5a.75.75 0 0 1 .75.75v10.5a.75.75 0 0 1-.75.75h-1.5A.75.75 0 0 1 4 13.25V2.75Zm5 0A.75.75 0 0 1 9.75 2h1.5a.75.75 0 0 1 .75.75v10.5a.75.75 0 0 1-.75.75h-1.5A.75.75 0 0 1 9 13.25V2.75Z"></path></svg>';
    }

    function syncUi(state) {
      if (state) lastState = Object.assign({}, lastState, state);
      if (!mountedRoot || !mountedRoot.isConnected) return;
      var playing = Boolean(lastState.playing);
      var toggle = mountedRoot.querySelector(".asm-toggle");
      var coverToggle = mountedRoot.querySelector(".asm-cover-button");
      var status = mountedRoot.querySelector(".asm-status");
      mountedRoot.dataset.playing = playing ? "true" : "false";
      mountedRoot.dataset.error = lastState.error ? "true" : "false";
      if (toggle) {
        toggle.innerHTML = playing ? pauseIcon() : playIcon();
        toggle.setAttribute("aria-label", playing ? "Pausar música" : "Reproduzir música");
        toggle.title = playing ? "Pausar música" : "Reproduzir música";
      }
      if (coverToggle) {
        coverToggle.innerHTML = playing ? pauseIcon() : playIcon();
        coverToggle.setAttribute("aria-label", playing ? "Pausar música" : "Reproduzir música");
        coverToggle.title = playing ? "Pausar música" : "Reproduzir música";
      }
      if (status) {
        if (lastState.error) status.textContent = lastState.error;
        else if (playing && lastState.audible) status.textContent = "Reproduzindo";
        else if (playing) status.textContent = "Reproduzindo";
        else if (lastState.ready) status.textContent = "Pronto";
        else if (lastState.coverReady) status.textContent = "Pronto para reproduzir";
        else status.textContent = "Carregando capa…";
      }
    }

    async function status() {
      var result = await apiJson("/api/pet/music", { cache: "no-store" });
      syncUi(result);
      return result;
    }

    async function play() {
      var result = await apiJson("/api/pet/music/play", { method: "POST" });
      syncUi(result);
      return result;
    }

    async function pause() {
      var result = await apiJson("/api/pet/music/pause", { method: "POST" });
      syncUi(result);
      return result;
    }

    async function toggle() {
      var result = await apiJson("/api/pet/music/toggle", { method: "POST" });
      syncUi(result);
      return result;
    }

    function buildCard() {
      var card = document.createElement("section");
      card.setAttribute("data-aelite-sidebar-music", "true");
      card.setAttribute("aria-label", "Player de música");
      card.innerHTML = '' +
        '<div class="asm-frame">' +
          '<img class="asm-cover" alt="Capa do vídeo — ' + TRACK.title.replace(/"/g, "&quot;") + '" src="' + TRACK.thumbnail + '">' +
          '<span class="asm-cover-shade" aria-hidden="true"></span>' +
          '<button class="asm-cover-button" type="button" aria-label="Reproduzir música" title="Reproduzir música">' + playIcon() + '</button>' +
          '<span class="asm-frame-label">YouTube · ' + TRACK.author + '</span>' +
        '</div>' +
        '<div class="asm-meta">' +
          '<div class="asm-copy">' +
            '<strong class="asm-title" title="' + TRACK.title.replace(/"/g, "&quot;") + '">' + TRACK.title + '</strong>' +
            '<a class="asm-link" href="' + TRACK.url + '" target="_blank" rel="noopener noreferrer" title="' + TRACK.url + '">' + TRACK.url + '</a>' +
          '</div>' +
          '<button class="asm-toggle" type="button" aria-label="Reproduzir música" title="Reproduzir música">' + playIcon() + '</button>' +
          '<div class="asm-status" role="status" aria-live="polite">Carregando capa…</div>' +
        '</div>';

      var cover = card.querySelector(".asm-cover");
      if (cover) {
        cover.addEventListener("load", function () {
          lastState.coverReady = true;
          syncUi();
          log("cover-ready", { src: cover.currentSrc || cover.src, videoId: TRACK.videoId });
        });
        cover.addEventListener("error", function () {
          if (cover.getAttribute("src") !== TRACK.thumbnailFallback) cover.setAttribute("src", TRACK.thumbnailFallback);
        }, { once: true });
        if (cover.complete && cover.naturalWidth > 0) {
          lastState.coverReady = true;
        }
      }

      function bindToggle(button) {
        if (!button) return;
        button.addEventListener("click", function () {
          var controls = card.querySelectorAll(".asm-toggle,.asm-cover-button");
          controls.forEach(function (item) { item.disabled = true; });
          lastState.error = null;
          syncUi();
          toggle().then(function (result) {
            log("toggle-result", {
              playing: Boolean(result.playing),
              audible: Boolean(result.audible),
              currentTime: Number(result.currentTime || 0),
              readyState: Number(result.readyState || 0)
            });
          }).catch(function (error) {
            lastState.error = error && error.message ? error.message : "Falha ao alternar a música.";
            syncUi();
            log("toggle-error", { message: lastState.error });
          }).finally(function () {
            controls.forEach(function (item) { item.disabled = false; });
          });
        });
      }

      bindToggle(card.querySelector(".asm-toggle"));
      bindToggle(card.querySelector(".asm-cover-button"));

      return card;
    }

    function bindRuntimeEvents() {
      if (runtimeEventsBound) return;
      if (!window.aeliteRuntime || typeof window.aeliteRuntime.onMusicState !== "function") return;
      runtimeEventsBound = true;
      window.aeliteRuntime.onMusicState(function (payload) {
        var state = payload && payload.state ? payload.state : payload;
        if (state) syncUi(state);
      });
    }

    function ensureMounted() {
      var nav = document.querySelector('body[data-page="docs"] [data-sidebar-nav="true"]');
      if (!nav) return false;

      var current = nav.querySelector('[data-aelite-sidebar-music="true"]');
      if (nav.getAttribute("data-revo-detail-open") === "true") {
        if (current && current.isConnected) current.remove();
        mountedRoot = null;
        return false;
      }

      if (current && current.isConnected) {
        bindRuntimeEvents();
        mountedRoot = current;
        syncUi();
        return true;
      }

      ensureStyles();
      bindRuntimeEvents();
      mountedRoot = buildCard();
      nav.appendChild(mountedRoot);
      syncUi();
      // Um único snapshot inicial cobre o caso em que a música já estava tocando
      // antes desta página carregar. Depois disso, somente eventos push atualizam a UI.
      window.setTimeout(function () { status().catch(function () {}); }, 120);
      log("mounted");
      return true;
    }

    window.__aeliteSidebarMusic = {
      status: status,
      play: play,
      pause: pause,
      toggle: toggle
    };

    document.addEventListener("docs:content-updated", function () {
      window.setTimeout(ensureMounted, 50);
    });

    document.addEventListener("revo:sidebar-detail-state", function () {
      window.setTimeout(ensureMounted, 0);
    });

    window.addEventListener("load", ensureMounted, { once: true });
    ensureMounted();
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
