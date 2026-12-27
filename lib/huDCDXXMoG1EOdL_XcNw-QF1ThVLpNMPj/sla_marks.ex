defmodule AEliteEstrangeiraWeb.SlaMarks do
  @moduledoc """
  SLA first-frame/heartbeat marks and the 429 backoff fetch, owned by
  the server.

  There is no sla-marks.js source: the served JavaScript is generated
  here and rendered by the root layout as a data URI, in the same
  position and without defer, exactly as the file was served before.
  The same pattern as DragNotice.

  The decision and configuration live in this module: the global
  names other generated scripts read (`__sla_first_frame`,
  `__sla_first_heartbeat` and `__eliteBackoff`, the last one named by
  SpaRouter), the retry status, the attempt ceiling and the backoff
  base and cap. What stays in the browser is the minimal physical
  sensor/actuator: animation frames, `performance.now()`, fetch and
  timers. It makes no decision of its own.
  """

  @config %{
    "firstFrameGlobal" => "__sla_first_frame",
    "firstHeartbeatGlobal" => "__sla_first_heartbeat",
    "backoffGlobal" => "__eliteBackoff",
    "retryStatus" => 429,
    "maxAttempt" => 5,
    "baseDelayMs" => 1000,
    "maxDelayMs" => 30000
  }

  @doc "The configuration the generated script is built from."
  def config, do: @config

  @doc """
  Whether a response is retried, exactly as the generated script
  decides: only the retry status, and never at or past the attempt
  ceiling.
  """
  def retry?(status, attempt) when is_integer(status) and is_integer(attempt) do
    status == @config["retryStatus"] and attempt < @config["maxAttempt"]
  end

  @doc "The exponential backoff base for an attempt, capped."
  def base_delay_ms(attempt) when is_integer(attempt) and attempt >= 0 do
    min(@config["maxDelayMs"], @config["baseDelayMs"] * Integer.pow(2, attempt))
  end

  @doc """
  The wait before the next attempt, exactly as the generated script
  computes it: `Retry-After` in seconds wins when it is longer than
  the jittered half-to-full base delay. `random_fraction` is the
  browser's `Math.random()` value, passed in so the decision itself
  stays pure and testable here.
  """
  def wait_ms(retry_after_seconds, attempt, random_fraction)
      when is_number(retry_after_seconds) and is_number(random_fraction) do
    base = base_delay_ms(attempt)
    max(retry_after_seconds * 1000, base / 2 + random_fraction * (base / 2))
  end

  @template ~S"""
  (() => {
    "use strict";
    const CONFIG = __ELITE_CONFIG__;
    if (window[CONFIG.firstFrameGlobal] === undefined) {
      requestAnimationFrame(() => {
        if (window[CONFIG.firstFrameGlobal] === undefined) {
          window[CONFIG.firstFrameGlobal] = performance.now();
        }
      });
    }
    if (window[CONFIG.firstHeartbeatGlobal] === undefined) {
      window[CONFIG.firstHeartbeatGlobal] = performance.now();
    }
    window[CONFIG.backoffGlobal] = async (url, options = {}, attempt = 0) => {
      const response = await fetch(url, options);
      if (response.status !== CONFIG.retryStatus || attempt >= CONFIG.maxAttempt) return response;
      const retryAfter = Number(response.headers.get("retry-after")) || 0;
      const base = Math.min(CONFIG.maxDelayMs, CONFIG.baseDelayMs * 2 ** attempt);
      const wait = Math.max(retryAfter * 1000, base / 2 + Math.random() * (base / 2));
      await new Promise((resolve) => setTimeout(resolve, wait));
      return window[CONFIG.backoffGlobal](url, options, attempt + 1);
    };
  })();
  """

  @js String.replace(@template, "__ELITE_CONFIG__", Jason.encode!(@config))
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  @doc "The generated JavaScript for the SLA marks and backoff fetch."
  def js, do: @js

  @doc "The generated JavaScript as a base64 data URI, ready to serve."
  def data_uri, do: @data_uri
end
