defmodule AEliteEstrangeira.Detection.MultilineJoin do
  @moduledoc false

  @start ~r/^\d{4}-\d{2}-\d{2}[T ]/

  def join(lines) do
    lines
    |> Enum.reduce([], fn line, acc ->
      cond do
        Regex.match?(@start, line) -> [line | acc]
        acc == [] -> [line]
        true -> [hd(acc) <> "\n" <> line | tl(acc)]
      end
    end)
    |> Enum.reverse()
  end
end
