defmodule AEliteEstrangeira.Detection.CoverageCheck do
  @moduledoc false

  def collapsed?(current, median), do: median > 0 and current / median < 0.2

  def volatility_rank(name) do
    cond do
      String.contains?(name, "prefetch") -> 1
      String.contains?(name, "dns") -> 2
      String.contains?(name, "arp") -> 3
      true -> 9
    end
  end
end
