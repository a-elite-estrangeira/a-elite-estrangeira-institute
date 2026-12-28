defmodule AEliteEstrangeiraWeb.BootMarks do
  @moduledoc false

  @config %{
    "firstFrameGlobal" => "__sla_first_frame",
    "firstHeartbeatGlobal" => "__sla_first_heartbeat",
    "backoffGlobal" => "__backoff",
    "retryStatus" => 429,
    "maxAttempt" => 5,
    "baseDelayMs" => 1000,
    "maxDelayMs" => 30000
  }

  def config, do: @config

  def retry?(status, attempt) when is_integer(status) and is_integer(attempt) do
    status == @config["retryStatus"] and attempt < @config["maxAttempt"]
  end

  def base_delay_ms(attempt) when is_integer(attempt) and attempt >= 0 do
    min(@config["maxDelayMs"], @config["baseDelayMs"] * Integer.pow(2, attempt))
  end

  def wait_ms(retry_after_seconds, attempt, random_fraction)
      when is_number(retry_after_seconds) and is_number(random_fraction) do
    base = base_delay_ms(attempt)
    max(retry_after_seconds * 1000, base / 2 + random_fraction * (base / 2))
  end

  @template ~S"""
  (() => {
    "use strict";
    const CONFIG = __SITE_CONFIG__;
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

  @js String.replace(@template, "__SITE_CONFIG__", Jason.encode!(@config))
  @data_uri "data:text/javascript;base64," <> Base.encode64(@js)

  def js, do: @js

  def data_uri, do: @data_uri
end
