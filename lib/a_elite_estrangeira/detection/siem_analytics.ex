defmodule AEliteEstrangeira.Detection.Event do
  @moduledoc false

  defstruct ts: nil,
            source: nil,
            process: nil,
            pid: nil,
            severity: nil,
            fields: %{},
            drop_reason: nil

  def normalize_ts(value) when is_integer(value) do
    value |> DateTime.from_unix!() |> DateTime.to_iso8601()
  end

  def normalize_ts(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, dt, _} -> dt |> DateTime.shift_zone!("Etc/UTC") |> DateTime.to_iso8601()
      _ -> nil
    end
  end

  def normalize_ts(_), do: nil
end

defmodule AEliteEstrangeira.Detection.LogPipeline do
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

defmodule AEliteEstrangeira.Detection.Multiline do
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

defmodule AEliteEstrangeira.Detection.Dedupe do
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

defmodule AEliteEstrangeira.Detection.Enrich do
  def classify_ip(ip) do
    case String.split(ip, ".") |> Enum.map(&Integer.parse/1) do
      [{127, _}, _, _, _] -> :loopback
      [{10, _}, _, _, _] -> :private
      [{172, _}, {b, _}, _, _] when b in 16..31 -> :private
      [{192, _}, {168, _}, _, _] -> :private
      [{_, _}, _, _, _] -> :public
      _ -> :unknown
    end
  end

  def parse_syslog_pri("<" <> rest) do
    case Integer.parse(rest) do
      {pri, ">" <> _} -> %{facility: div(pri, 8), severity: rem(pri, 8)}
      _ -> nil
    end
  end

  def parse_syslog_pri(_), do: nil

  def registered_part(domain) do
    domain |> String.split(".") |> Enum.take(-2) |> Enum.join(".")
  end
end

defmodule AEliteEstrangeira.Detection.FrequencyScore do
  @common ~w(th he in er an re on at en nd ti es or te of ed is it al ar st to nt ng se ha as ou io le ve co me de hi ri ro ic ne ea ra ce li ch ll be ma si om ur)

  def score(value) when is_binary(value) do
    chars = value |> String.downcase() |> String.replace(~r/[^a-z]/, "")
    bigrams = for <<a, b <- chars>>, do: <<a, b>>
    if bigrams == [], do: 0.0, else: Enum.count(bigrams, &(&1 in @common)) / length(bigrams) * 35
  end
end

defmodule AEliteEstrangeira.Detection.Aggregate do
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

defmodule AEliteEstrangeira.Detection.SpillQueue do
  def enqueue(dir, payload) do
    name = "#{System.system_time(:millisecond)}-#{:erlang.unique_integer([:positive])}.json"
    tmp = Path.join(dir, name <> ".tmp")

    with :ok <- File.mkdir_p(dir),
         :ok <- File.write(tmp, payload),
         :ok <- File.rename(tmp, Path.join(dir, name)) do
      {:ok, name}
    end
  end

  def drain(dir, fun, limit \\ 100) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.reject(&String.ends_with?(&1, ".tmp"))
        |> Enum.take(limit)
        |> Enum.flat_map(fn name ->
          path = Path.join(dir, name)

          case File.read(path) do
            {:ok, payload} ->
              case fun.(payload) do
                :ok ->
                  File.rm(path)
                  [:ok]

                {:ok, _} = result ->
                  File.rm(path)
                  [result]

                other ->
                  [other]
              end

            {:error, _reason} ->
              []
          end
        end)

      {:error, _reason} ->
        []
    end
  end
end
