defmodule AEliteEstrangeira.Detection.LogonAnalysis do
  @moduledoc false

  def brute_force?(failures, minutes), do: failures >= 10 and minutes <= 5

  def remote_spawn?(events) do
    kinds = Enum.map(events, & &1.kind)

    :logon_type3 in kinds and :process_created in kinds and
      Enum.find_index(kinds, &(&1 == :logon_type3)) <
        Enum.find_index(kinds, &(&1 == :process_created))
  end
end
