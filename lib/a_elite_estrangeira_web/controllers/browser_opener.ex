defmodule AEliteEstrangeiraWeb.BrowserOpener do

  @open_event "open_browser"
  @monitor_send_event "monitor_send"
  @monitor_response_event "monitor_response"
  @monitor_prefix "monitor_send\n"
  @cdp_snapshot_event "cdp_snapshot"
  @cdp_snapshot_prefix "cdp_snapshot\n"

  def open_event, do: @open_event
  def monitor_send_event, do: @monitor_send_event
  def monitor_response_event, do: @monitor_response_event
  def cdp_snapshot_event, do: @cdp_snapshot_event

  def open_message(url) when is_binary(url), do: url

  def monitor_message(text) when is_binary(text), do: @monitor_prefix <> text

  def cdp_snapshot_message(text) when is_binary(text), do: @cdp_snapshot_prefix <> text

  def open_payload(url), do: %{url: url}
  def monitor_payload(text), do: %{text: text}
  def cdp_snapshot_payload(text), do: %{text: text}
end
