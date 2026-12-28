defmodule AEliteEstrangeira.Detection.EventAggregate do
  @moduledoc false

  def window_counts(events, key_fun, window_sec) do
    Enum.reduce(events, %{}, fn e, acc ->
      key = {key_fun.(e), div(e.ts, window_sec) * window_sec}
      Map.update(acc, key, 1, &(&1 + 1))
    end)
  end

  def top_keys(events, key_fun, n) do
    events |> Enum.frequencies_by(key_fun) |> Enum.sort_by(fn {_, c} -> -c end) |> Enum.take(n)
  end

  def long_tail(events, key_fun, max_count \\ 1) do
    events |> Enum.frequencies_by(key_fun) |> Enum.filter(fn {_, c} -> c <= max_count end)
  end

  def repetition(timestamps, x, y_seconds) do
    sorted = timestamps |> Enum.sort() |> List.to_tuple()
    count = tuple_size(sorted)

    triggered =
      count > 0 and x > 0 and
        Enum.any?(0..(count - 1), fn i ->
          j = min(i + x - 1, count - 1)
          i + x - 1 < count and elem(sorted, j) - elem(sorted, i) <= y_seconds
        end)

    %{triggered: triggered, count: count, window: y_seconds}
  end
end
