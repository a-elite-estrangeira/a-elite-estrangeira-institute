defmodule AEliteEstrangeira.Detection.BaselineDiff do
  @moduledoc false

  @tracked [:path_hash, :content_hash, :mode]

  def diff(baseline, current) do
    base = Map.new(baseline, &{&1.name_hash, &1})
    seen = MapSet.new(current, & &1.name_hash)

    removed =
      baseline
      |> Enum.map(& &1.name_hash)
      |> Enum.reject(&MapSet.member?(seen, &1))

    Enum.reduce(current, %{unknown: [], known_changed: [], removed: removed}, fn item, acc ->
      cond do
        not Map.has_key?(base, item.name_hash) ->
          %{acc | unknown: [item.name_hash | acc.unknown]}

        changed?(base[item.name_hash], item) ->
          %{acc | known_changed: [item.name_hash | acc.known_changed]}

        true ->
          acc
      end
    end)
  end

  defp changed?(before, now) do
    Enum.any?(@tracked, fn field ->
      Map.has_key?(before, field) and Map.has_key?(now, field) and
        Map.fetch!(before, field) != Map.fetch!(now, field)
    end)
  end
end
