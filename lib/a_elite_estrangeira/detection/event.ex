defmodule AEliteEstrangeira.Detection.Event do
  @moduledoc false

  defstruct ts: nil,
            source: nil,
            process: nil,
            pid: nil,
            severity: nil,
            fields: %{},
            drop_reason: nil

  def normalize_ts(value) when is_integer(value) do
    value |> DateTime.from_unix!() |> DateTime.to_iso8601()
  end

  def normalize_ts(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _} -> dt |> DateTime.shift_zone!("Etc/UTC") |> DateTime.to_iso8601()
      _ -> nil
    end
  end

  def normalize_ts(_), do: nil
end
