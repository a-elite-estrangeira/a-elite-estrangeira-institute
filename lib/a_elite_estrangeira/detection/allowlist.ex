defmodule AEliteEstrangeira.Detection.Allowlist do
  @moduledoc false

  def check(value, allowed) do
    cond do
      value in allowed -> :allow
      Enum.any?(allowed, &(distance(value, &1) <= 4)) -> :similar
      true -> :deny
    end
  end

  defp distance(a, b) do
    la = String.graphemes(a)
    lb = String.graphemes(b)

    rows =
      Enum.reduce(Enum.with_index(la, 1), [Enum.to_list(0..length(lb))], fn {ca, i},
                                                                            [prev | _] = acc ->
        row =
          Enum.reduce(Enum.with_index(lb, 1), [i], fn {cb, j}, [left | _] = row_acc ->
            cost = if ca == cb, do: 0, else: 1
            [min(min(left + 1, Enum.at(prev, j) + 1), Enum.at(prev, j - 1) + cost) | row_acc]
          end)
          |> Enum.reverse()

        [row | acc]
      end)

    rows |> hd() |> List.last()
  end
end
