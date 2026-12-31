defmodule AEliteEstrangeira.PersonalitySynthesizerClock do
  @moduledoc false

  @positions [
    %{
      hour: 12,
      temperament: "dominant, aggressive, impulsive, authoritarian, pioneer",
      opposite: 6
    },
    %{hour: 1, temperament: "dominant by nature, didactic, questioning mind", opposite: 7},
    %{hour: 2, temperament: "more mental, social affability decreasing", opposite: 8},
    %{
      hour: 3,
      temperament:
        "intellectual, arrogant, cynical, mystical and abstract, thinker over collaborator",
      opposite: 9
    },
    %{
      hour: 4,
      temperament: "genius, pure intellectual, thinker over doer, introspective",
      opposite: 10
    },
    %{
      hour: 5,
      temperament: "practical, constant, dependent, flexible, good at office work",
      opposite: 11
    },
    %{
      hour: 6,
      temperament: "consistent, devoted, dedicated, receptive, generous, faithful",
      opposite: 12
    },
    %{
      hour: 7,
      temperament: "keeps the qualities of six, with more social inclination",
      opposite: 1
    },
    %{
      hour: 8,
      temperament: "does more than thinks, pleasant, sociable, humor when talk turns serious",
      opposite: 2
    },
    %{
      hour: 9,
      temperament: "emotional, gregarious, earthy, sociable, humor in serious debate",
      opposite: 3
    },
    %{
      hour: 10,
      temperament:
        "assertive, need to dominate, affability sacrificed, friend of the four o'clock",
      opposite: 4
    },
    %{hour: 11, temperament: "authoritarian stereotype, exceeded only by twelve", opposite: 5}
  ]

  def positions, do: @positions

  def position(hour) when is_integer(hour) do
    case rem(hour, 12) do
      0 -> 12
      value -> value
    end
  end

  def at_hour(hour) when is_integer(hour) do
    wanted = position(hour)
    Enum.find(@positions, &(&1.hour == wanted))
  end

  def current(now \\ DateTime.utc_now()) do
    {local, zone} = local_time(now)
    entry = at_hour(local.hour)
    opposite = at_hour(entry.opposite)

    %{
      position: entry.hour,
      temperament: entry.temperament,
      opposite: opposite.hour,
      opposite_temperament: opposite.temperament,
      local_time: DateTime.to_iso8601(local),
      time_zone: zone
    }
  end

  def line(now \\ DateTime.utc_now()) do
    clock = current(now)

    "Synthesizer clock: position #{clock.position} (#{clock.temperament}); " <>
      "opposite #{clock.opposite} completes (#{clock.opposite_temperament}); " <>
      "local time #{clock.local_time} #{clock.time_zone}. Time is a named ingredient."
  end

  defp local_time(now) do
    case DateTime.shift_zone(now, "America/Sao_Paulo") do
      {:ok, local} -> {local, "America/Sao_Paulo"}
      _ -> {DateTime.add(now, -3 * 3600, :second), "UTC-3 declared"}
    end
  end
end
