defmodule AEliteEstrangeira.Detection.HostScore do
  @moduledoc false

  def score(signals) do
    total = Enum.sum(Map.values(signals))

    tag =
      cond do
        Map.get(signals, :active_malware, 0) > 0 -> :red
        Map.get(signals, :persistence, 0) > 0 -> :blue
        Map.get(signals, :valid_logon_abuse, 0) > 0 -> :green
        true -> :none
      end

    %{score: total, tag: tag}
  end
end
