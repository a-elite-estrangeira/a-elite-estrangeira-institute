defmodule AEliteEstrangeira.Detection.EventEnrich do
  @moduledoc false

  def classify_ip(ip) do
    case String.split(ip, ".") |> Enum.map(&Integer.parse/1) do
      [{127, _}, _, _, _] -> :loopback
      [{10, _}, _, _, _] -> :private
      [{172, _}, {b, _}, _, _] when b in 16..31 -> :private
      [{192, _}, {168, _}, _, _] -> :private
      [{_, _}, _, _, _] -> :public
      _ -> :unknown
    end
  end

  def parse_syslog_pri("<" <> rest) do
    case Integer.parse(rest) do
      {pri, ">" <> _} -> %{facility: div(pri, 8), severity: rem(pri, 8)}
      _ -> nil
    end
  end

  def parse_syslog_pri(_), do: nil

  def registered_part(domain) do
    domain |> String.split(".") |> Enum.take(-2) |> Enum.join(".")
  end
end
