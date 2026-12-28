defmodule AEliteEstrangeira.Detection.LineDedupe do
  @moduledoc false

  def collapse(lines) do
    lines
    |> Enum.reduce([], fn line, acc ->
      case acc do
        [%{line_hash: h, repeat_count: n} | rest] ->
          if h == hash(line),
            do: [%{line_hash: h, repeat_count: n + 1} | rest],
            else: [%{line_hash: hash(line), repeat_count: 1} | acc]

        [] ->
          [%{line_hash: hash(line), repeat_count: 1}]
      end
    end)
    |> Enum.reverse()
  end

  defp hash(v), do: :crypto.hash(:sha256, v) |> Base.encode16(case: :lower) |> binary_part(0, 16)
end
