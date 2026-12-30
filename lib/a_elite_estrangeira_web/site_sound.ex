defmodule AEliteEstrangeiraWeb.SiteSound do
  @moduledoc false

  @config %{
    "urls" => %{
      "ambient" =>
        "https://res.cloudinary.com/letxdnsv/video/upload/v1797352500/10bde3adfaa6a2a8df55bd716e59bd73e9f70854.mp3?v=20261107-audiofix2",
      "headerHover" =>
        "https://res.cloudinary.com/letxdnsv/video/upload/v1797352501/42b6a9b08660d057fb6bf6da5c3d567435f5e895.mp3?v=20261107-audiofix2",
      "footerHover" =>
        "https://res.cloudinary.com/letxdnsv/video/upload/v1797352502/700a27aebe55c422bf00ff0bd51a6b70d9feb626.mp3?v=20261107-audiofix2"
    },
    "storageKey" => "asound-enabled",
    "storedOn" => "on",
    "storedOff" => "off",
    "masterGain" => 0.78,
    "ambientVolume" => 0.13,
    "cueGains" => %{
      "headerHover" => 1.0,
      "footerHover" => 0.2
    },
    "cueThrottleMs" => 70,
    "ambientAttemptThrottleMs" => 900,
    "headerHoverSelector" => ".navigation-menu_trigger__AmZ48, .navigation-menu_link__vSiGj",
    "footerHoverSelector" => "footer a, #profile-menu a, #lang-card .lang-item",
    "changeEvent" => "sound:change",
    "toggleSelector" => "[data-sound-toggle]",
    "hoverVideoSelector" => ".sound-hover",
    "activeVideoSelector" => ".sound-active",
    "reducedMotionQuery" => "(prefers-reduced-motion: reduce)",
    "labels" => %{
      "enable" => "Enable sound",
      "disable" => "Disable sound"
    },
    "datasetOn" => "on",
    "datasetOff" => "off",
    "loaderEvents" => ["pointerdown", "keydown", "touchstart"],
    "audioMeta" => "audio-src",
    "toggleMeta" => "sound-toggle-src"
  }

  @audio_config Map.take(@config, [
                  "urls",
                  "storageKey",
                  "storedOn",
                  "storedOff",
                  "masterGain",
                  "ambientVolume",
                  "cueGains",
                  "cueThrottleMs",
                  "ambientAttemptThrottleMs",
                  "headerHoverSelector",
                  "footerHoverSelector",
                  "changeEvent"
                ])
  @toggle_config Map.take(@config, [
                   "toggleSelector",
                   "hoverVideoSelector",
                   "activeVideoSelector",
                   "reducedMotionQuery",
                   "labels",
                   "datasetOn",
                   "datasetOff",
                   "changeEvent"
                 ])
  @loader_config Map.take(@config, ["loaderEvents", "audioMeta", "toggleMeta", "toggleSelector"])

  @audio_template ~S"""
  (function () {
    "use strict";
    var CONFIG = __SITE_CONFIG__;

    var root = document.documentElement;
    if (root.dataset.AudioReady === "true") return;
    root.dataset.AudioReady = "true";

    var AUDIO_URLS = CONFIG.urls;

    var audioRuntime = null;
    var SOUND_STORAGE_KEY = CONFIG.storageKey;
    var audioEnabled = false;
    try { audioEnabled = localStorage.getItem(SOUND_STORAGE_KEY) === CONFIG.storedOn; } catch (_) {}
    function soundAllowed() { return audioEnabled; }

    var ambientGestureListenersReady = false;
    var activeHeaderTarget = null;
    var activeFooterTextTarget = null;

    function decodeAudioAsset(context, url) {
      return fetch(url, {
        cache: "default",
        credentials: "same-origin"
      }).then(function (response) {
        if (!response.ok) throw new Error("audio asset failed: " + response.status + " (" + url + ")");
        return response.arrayBuffer();
      }).then(function (data) {
        return context.decodeAudioData(data);
      }).catch(function (error) {
        console.warn("Audio asset could not be decoded:", error);
        return null;
      });
    }

    function ensureAudioRuntime() {
      if (audioRuntime) return audioRuntime;

      var AudioContextCtor = window.AudioContext || window.webkitAudioContext;
      if (!AudioContextCtor) return null;

      var context;
      try {
        context = new AudioContextCtor({ latencyHint: "interactive" });
      } catch (_) {
        context = new AudioContextCtor();
      }

      var master = context.createGain();
      master.gain.value = audioEnabled ? CONFIG.masterGain : 0;
      master.connect(context.destination);

      var runtime = {
        context: context,
        master: master,
        ambient: null,
        headerHover: null,
        footerHover: null,
        ambientSource: null,
        mediaAmbient: null,
        mediaAmbientStarted: false,
        mediaAmbientStartPromise: null,
        lastAmbientMediaAttemptAt: -Infinity,
        lastAmbientMediaAttemptType: null,
        started: false,
        ambientStartPromise: null,
        lastHeaderHoverAt: 0,
        lastFooterHoverAt: 0,
        promises: {}
      };

      try {
        runtime.mediaAmbient = new Audio(AUDIO_URLS.ambient);
        runtime.mediaAmbient.loop = true;
        runtime.mediaAmbient.preload = "auto";
        runtime.mediaAmbient.volume = audioEnabled ? CONFIG.ambientVolume : 0;
        runtime.mediaAmbient.playsInline = true;
      } catch (_) {
        runtime.mediaAmbient = null;
      }

      audioRuntime = runtime;


      return runtime;
    }

    function resumeAudioContext(runtime, event) {
      if (!runtime) return Promise.resolve(false);
      if (runtime.context.state === "running") return Promise.resolve(true);

      var activation = navigator.userActivation;
      var previouslyActivated = activation
        ? (activation.isActive || activation.hasBeenActive)
        : !!(event && (
            event.type === "pointerdown" ||
            event.type === "keydown" ||
            event.type === "touchend"
          ));
      if (!previouslyActivated) return Promise.resolve(false);

      try {
        return runtime.context.resume().then(function () {
          return runtime.context.state === "running";
        }).catch(function () {
          return false;
        });
      } catch (_) {
        return Promise.resolve(false);
      }
    }

    function removeAmbientGestureListeners() {
      if (!ambientGestureListenersReady) return;
      window.removeEventListener("pointerover", onPotentialAudioGesture, true);
      window.removeEventListener("pointermove", onPotentialAudioGesture, true);
      window.removeEventListener("pointerdown", onPotentialAudioGesture, true);
      window.removeEventListener("keydown", onPotentialAudioGesture, true);
      window.removeEventListener("wheel", onDownwardWheelAudioGesture, true);
      window.removeEventListener("scroll", onDownwardScrollAudioGesture, true);
      window.removeEventListener("touchmove", onPotentialAudioGesture, true);
      ambientGestureListenersReady = false;
    }

    function startAmbientAudio(event) {
      if (!soundAllowed()) return Promise.resolve(false);
      var runtime = ensureAudioRuntime();
      if (!runtime) return Promise.resolve(false);
      if (runtime.ambientStartPromise) return runtime.ambientStartPromise;

      runtime.ambientStartPromise = (async function () {
        if (runtime.mediaAmbientStarted) {
          runtime.started = true;
          removeAmbientGestureListeners();
          return true;
        }
        if (!runtime.mediaAmbient) return false;

        var nowMs = performance.now();
        var attemptType = event && event.type ? event.type : "unknown";
        if (
          attemptType === runtime.lastAmbientMediaAttemptType &&
          nowMs - runtime.lastAmbientMediaAttemptAt < CONFIG.ambientAttemptThrottleMs
        ) return false;
        runtime.lastAmbientMediaAttemptAt = nowMs;
        runtime.lastAmbientMediaAttemptType = attemptType;

        if (!runtime.mediaAmbientStartPromise) {
          runtime.mediaAmbientStartPromise = runtime.mediaAmbient.play().then(function () {
            runtime.mediaAmbientStarted = true;
            runtime.started = true;
            removeAmbientGestureListeners();
            return true;
          }).catch(function () {
            return false;
          }).finally(function () {
            runtime.mediaAmbientStartPromise = null;
          });
        }

        return await runtime.mediaAmbientStartPromise;
      })().catch(function (error) {
        console.warn("Ambient audio could not start:", error);
        return false;
      }).finally(function () {
        runtime.ambientStartPromise = null;
      });

      return runtime.ambientStartPromise;
    }

    function onPotentialAudioGesture(event) {
      if (!soundAllowed()) return;
      if (!event || event.isTrusted === false) return;
      startAmbientAudio(event);
    }

    function onDownwardWheelAudioGesture(event) {
      if (!event || event.isTrusted === false || event.deltaY <= 0) return;
      onPotentialAudioGesture(event);
    }

    var lastObservedScrollY = window.scrollY || 0;

    function onDownwardScrollAudioGesture(event) {
      var currentScrollY = window.scrollY || document.documentElement.scrollTop || 0;
      var movingDown = currentScrollY > lastObservedScrollY;
      lastObservedScrollY = currentScrollY;
      if (movingDown) onPotentialAudioGesture(event);
    }

    function setupAmbientAudioStart() {
      if (ambientGestureListenersReady) return;
      ambientGestureListenersReady = true;

      window.addEventListener("pointerover", onPotentialAudioGesture, {
        capture: true,
        passive: true
      });
      window.addEventListener("pointermove", onPotentialAudioGesture, {
        capture: true,
        passive: true
      });

      window.addEventListener("wheel", onDownwardWheelAudioGesture, {
        capture: true,
        passive: true
      });
      window.addEventListener("scroll", onDownwardScrollAudioGesture, {
        capture: true,
        passive: true
      });
      window.addEventListener("touchmove", onPotentialAudioGesture, {
        capture: true,
        passive: true
      });

      window.addEventListener("pointerdown", onPotentialAudioGesture, {
        capture: true,
        passive: true
      });
      window.addEventListener("keydown", onPotentialAudioGesture, true);
    }

    async function playNavigationCue(kind) {
      if (!soundAllowed()) return false;
      var runtime = ensureAudioRuntime();
      if (!runtime) return false;

      var name = kind === "footerHover" ? "footerHover" : "headerHover";
      if (!runtime[name] && !runtime.promises[name]) {
        runtime.promises[name] = decodeAudioAsset(runtime.context, AUDIO_URLS[name]).then(function (buffer) {
          runtime[name] = buffer;
          return buffer;
        });
      }
      if (!runtime[name] && runtime.promises[name]) {
        await runtime.promises[name];
      }
      if (!runtime[name]) return false;

      var resumed = await resumeAudioContext(runtime);
      if (!resumed) return false;

      var nowMs = performance.now();
      var stamp = name === "footerHover" ? "lastFooterHoverAt" : "lastHeaderHoverAt";
      if (nowMs - runtime[stamp] < CONFIG.cueThrottleMs) return false;
      runtime[stamp] = nowMs;

      try {
        var source = runtime.context.createBufferSource();
        var gain = runtime.context.createGain();
        source.buffer = runtime[name];
        gain.gain.value = name === "footerHover" ? CONFIG.cueGains.footerHover : CONFIG.cueGains.headerHover;
        source.connect(gain);
        gain.connect(runtime.master);
        source.start(0);
        return true;
      } catch (error) {
        console.warn("Hover audio could not play:", error);
        return false;
      }
    }

    var HEADER_HOVER_SELECTOR = CONFIG.headerHoverSelector;

    function setupHeaderHoverAudio() {
      document.addEventListener("pointerover", function (event) {
        var origin = event.target && event.target.nodeType === 3
          ? event.target.parentElement
          : event.target;
        var candidate = origin && origin.closest
          ? origin.closest(HEADER_HOVER_SELECTOR)
          : null;

        if (!candidate) {
          activeHeaderTarget = null;
          return;
        }

        var previous = event.relatedTarget;
        if (previous && candidate.contains(previous)) return;
        if (candidate === activeHeaderTarget) return;

        activeHeaderTarget = candidate;
        playNavigationCue("headerHover").then(function (played) {
          if (!played && activeHeaderTarget === candidate) {
            activeHeaderTarget = null;
          }
        });
      }, true);

      document.addEventListener("pointerout", function (event) {
        if (!activeHeaderTarget) return;
        var origin = event.target && event.target.nodeType === 3
          ? event.target.parentElement
          : event.target;
        if (!origin || !(origin === activeHeaderTarget || activeHeaderTarget.contains(origin))) return;

        var next = event.relatedTarget;
        if (!next || !activeHeaderTarget.contains(next)) activeHeaderTarget = null;
      }, true);
    }

    function pointerHitsRenderedText(element, event) {
      if (!element || !event) return false;

      var walker = document.createTreeWalker(element, NodeFilter.SHOW_TEXT);
      var node;
      while ((node = walker.nextNode())) {
        if (!node.nodeValue || !node.nodeValue.trim()) continue;
        var range = document.createRange();
        range.selectNodeContents(node);
        var rects = range.getClientRects();

        for (var index = 0; index < rects.length; index += 1) {
          var rect = rects[index];
          if (
            event.clientX >= rect.left &&
            event.clientX <= rect.right &&
            event.clientY >= rect.top &&
            event.clientY <= rect.bottom
          ) {
            return true;
          }
        }
      }

      return false;
    }

    function setupFooterTextHoverAudio() {
      document.addEventListener("pointermove", function (event) {
        var origin = event.target && event.target.nodeType === 3
          ? event.target.parentElement
          : event.target;
        var candidate = origin && origin.closest
          ? origin.closest(CONFIG.footerHoverSelector)
          : null;

        if (!candidate || !pointerHitsRenderedText(candidate, event)) {
          activeFooterTextTarget = null;
          return;
        }

        if (candidate === activeFooterTextTarget) return;
        activeFooterTextTarget = candidate;

        playNavigationCue("footerHover").then(function (played) {
          if (!played && activeFooterTextTarget === candidate) {
            activeFooterTextTarget = null;
          }
        });
      }, { passive: true });

      document.addEventListener("pointerout", function (event) {
        if (!activeFooterTextTarget) return;
        var next = event.relatedTarget;
        if (!next || !activeFooterTextTarget.contains(next)) {
          activeFooterTextTarget = null;
        }
      }, { passive: true });
    }

    function setupVisibilityAudioHandling() {
      document.addEventListener("visibilitychange", function () {
        if (!audioRuntime) return;
        if (document.hidden) {
          audioRuntime.context.suspend().catch(function () {});
          if (audioRuntime.mediaAmbient && audioRuntime.mediaAmbientStarted) {
            try { audioRuntime.mediaAmbient.pause(); } catch (_) {}
          }
        } else if (audioEnabled && audioRuntime.started) {
          var previouslyActivated = navigator.userActivation
            ? (navigator.userActivation.isActive || navigator.userActivation.hasBeenActive)
            : true;
          if (previouslyActivated) {
            audioRuntime.context.resume().catch(function () {});
          }
          if (audioRuntime.mediaAmbient && audioRuntime.mediaAmbientStarted) {
            audioRuntime.mediaAmbient.play().catch(function () {});
          }
        }
      });
    }

    function setSoundEnabled(nextValue, event) {
      var next = !!nextValue;
      if (next === audioEnabled) return audioEnabled;
      audioEnabled = next;
      try { localStorage.setItem(SOUND_STORAGE_KEY, next ? CONFIG.storedOn : CONFIG.storedOff); } catch (_) {}
      if (audioRuntime) {
        audioRuntime.master.gain.value = next ? CONFIG.masterGain : 0;
        if (audioRuntime.mediaAmbient) {
          audioRuntime.mediaAmbient.volume = next ? CONFIG.ambientVolume : 0;
          if (!next) {
            audioRuntime.mediaAmbient.pause();
            audioRuntime.mediaAmbientStarted = false;
          }
        }
      }
      if (next) {
        startAmbientAudio(event).catch(function () {});
        playNavigationCue("headerHover").catch(function () {});
      }
      window.dispatchEvent(new CustomEvent(CONFIG.changeEvent, { detail: { enabled: next } }));
      return audioEnabled;
    }
    window.SiteSound = Object.freeze({
      enabled: function () { return soundAllowed(); },
      setEnabled: setSoundEnabled
    });

    setupAmbientAudioStart();
    setupHeaderHoverAudio();
    setupFooterTextHoverAudio();
    setupVisibilityAudioHandling();
  })();
  """

  @toggle_template ~S"""
  (function () {
  "use strict";
  var CONFIG = __SITE_CONFIG__;
  var button=document.querySelector(CONFIG.toggleSelector);
  if(!button)return;
  var hoverVideo=button.querySelector(CONFIG.hoverVideoSelector);
  var activeVideo=button.querySelector(CONFIG.activeVideoSelector);
  var reducedMotion=window.matchMedia(CONFIG.reducedMotionQuery);
  function enabled(){return window.SiteSound?window.SiteSound.enabled():false;}
  function startVideo(video){
   if(!video||reducedMotion.matches)return;
   var promise=video.play();
   if(promise && promise.catch)promise.catch(function(){});
  }
  function stopVideo(video){if(video){video.pause();video.currentTime=0;}}
  function render(){
   var on=!!enabled();
   button.dataset.sound=on?CONFIG.datasetOn:CONFIG.datasetOff;
   button.setAttribute("aria-pressed",String(on));
   button.setAttribute("aria-label",on?CONFIG.labels.disable:CONFIG.labels.enable);
   if(on){stopVideo(hoverVideo);startVideo(activeVideo);}
   else {stopVideo(activeVideo);if(button.matches(":hover,:focus-visible"))startVideo(hoverVideo);else stopVideo(hoverVideo);}
  }
  button.addEventListener("click",function(event){
   if(!window.SiteSound)return;
   window.SiteSound.setEnabled(!window.SiteSound.enabled(),event);
   render();
  });
  button.addEventListener("pointerenter",function(){if(!enabled())startVideo(hoverVideo);});
  button.addEventListener("pointerleave",function(){stopVideo(hoverVideo);});
  button.addEventListener("focus",function(){if(!enabled())startVideo(hoverVideo);});
  button.addEventListener("blur",function(){stopVideo(hoverVideo);});
  window.addEventListener(CONFIG.changeEvent,render);
  render();
  window.addEventListener("load",render,{once:true});
  })();
  """

  @loader_template ~S"""
  (function () {
    "use strict";
    var CONFIG = __SITE_CONFIG__;
    var loaded = false;
    var nonce = document.currentScript ? document.currentScript.nonce : "";
    function src(name) {
      var meta = document.querySelector('meta[name="' + name + '"]');
      return meta ? meta.getAttribute("content") : null;
    }
    function loadScript(url, done) {
      if (!url) { done(); return; }
      var script = document.createElement("script");
      script.src = url;
      if (nonce) script.nonce = nonce;
      script.onload = done;
      script.onerror = done;
      document.head.appendChild(script);
    }
    function load() {
      if (loaded) return;
      loaded = true;
      loadScript(src(CONFIG.audioMeta), function () {
        loadScript(src(CONFIG.toggleMeta), function () {});
      });
    }
    CONFIG.loaderEvents.forEach(function (type) {
      window.addEventListener(type, load, { once: true, capture: true, passive: true });
    });
    var button = document.querySelector(CONFIG.toggleSelector);
    if (button) {
      button.addEventListener("pointerenter", load, { once: true });
      button.addEventListener("focus", load, { once: true });
    }
  })();
  """

  @audio_js String.replace(@audio_template, "__SITE_CONFIG__", Jason.encode!(@audio_config))
  @toggle_js String.replace(@toggle_template, "__SITE_CONFIG__", Jason.encode!(@toggle_config))
  @loader_js String.replace(@loader_template, "__SITE_CONFIG__", Jason.encode!(@loader_config))

  @audio_data_uri "data:text/javascript;base64," <> Base.encode64(@audio_js)
  @toggle_data_uri "data:text/javascript;base64," <> Base.encode64(@toggle_js)

  def audio_js, do: @audio_js

  def toggle_js, do: @toggle_js

  def loader_js, do: @loader_js

  def audio_data_uri, do: @audio_data_uri

  def toggle_data_uri, do: @toggle_data_uri
end
