defmodule AEliteEstrangeira.Detection.LogIntegrity do
  @moduledoc false

  def scan([]), do: %{cleared: false, gaps: 0, out_of_order: 0}

  def scan(records) do
    ids = Enum.map(records, & &1.record_id)

    %{
      cleared: Enum.any?(records, &(&1.event_id in [1102, 104])),
      gaps: Enum.zip(ids, tl(ids)) |> Enum.count(fn {a, b} -> b > a + 1 end),
      out_of_order: Enum.zip(records, tl(records)) |> Enum.count(fn {a, b} -> b.ts < a.ts end)
    }
  end
end
