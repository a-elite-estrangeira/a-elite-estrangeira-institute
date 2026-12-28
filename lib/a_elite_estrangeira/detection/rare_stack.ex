defmodule AEliteEstrangeira.Detection.RareStack do
  @moduledoc false

  def rare(observations, max_hosts \\ 3) do
    observations
    |> Enum.group_by(& &1.value_hash, & &1.host_hash)
    |> Enum.map(fn {value, hosts} -> {value, hosts |> Enum.uniq() |> length()} end)
    |> Enum.filter(fn {_, count} -> count <= max_hosts end)
    |> Enum.sort_by(fn {_, count} -> count end)
  end
end
