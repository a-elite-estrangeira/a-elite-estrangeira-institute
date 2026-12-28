defmodule AEliteEstrangeira.Detection.LogPipeline do
  @moduledoc false

  alias AEliteEstrangeira.Detection.Event

  def run(lines, opts \\ []) do
    drop = Keyword.get(opts, :drop, [])

    Enum.reduce(lines, %{kept: [], dropped: %{}}, fn line, acc ->
      cond do
        String.trim(line) == "" -> drop(acc, :empty)
        Enum.any?(drop, &String.contains?(line, &1)) -> drop(acc, :rule)
        true -> %{acc | kept: [%Event{fields: %{"line_hash" => hash(line)}} | acc.kept]}
      end
    end)
    |> Map.update!(:kept, &Enum.reverse/1)
  end

  defp drop(acc, reason), do: %{acc | dropped: Map.update(acc.dropped, reason, 1, &(&1 + 1))}
  defp hash(v), do: :crypto.hash(:sha256, v) |> Base.encode16(case: :lower) |> binary_part(0, 16)
end
