defmodule AEliteEstrangeira.Training do
  @moduledoc false

  @families ~w(surface microtask game magic)
  @species %{
    "surface" => "land",
    "microtask" => "worker",
    "game" => "short_range",
    "magic" => "long_range"
  }
  @rubric [
    "objective declared before the cycle, specific and falsifiable",
    "evidence measured from a real organ or surface, never invented",
    "known, to discover and allowed declared before acting",
    "verdict standing or disproven from the evidence, not from repetition",
    "practical decision or next step named from the verdict"
  ]
  @strategy %{
    "mapBeforeDescending" => true,
    "respawn" => "watchdog",
    "lootOwner" => "owner",
    "doNotPullBoss" => true,
    "leaveAlive" => true
  }

  def families, do: @families

  def enrich(definition, metrics \\ nil)

  def enrich(%{"name" => name, "family" => family} = definition, metrics)
      when family in @families do
    definition =
      definition
      |> Map.put_new("species", @species[family])
      |> Map.put("academy", family)
      |> Map.put_new("level", 1)
      |> Map.put_new("minLevel", 1)
      |> Map.put_new("rubric", @rubric)
      |> Map.put_new("training", awaiting_training(name))
      |> Map.put_new("strategy", @strategy)

    if is_map(metrics), do: calibrate(definition, metrics), else: definition
  end

  def enrich(definition, _metrics), do: definition

  def calibrate(%{"name" => name} = definition, metrics) when is_map(metrics) do
    actions = surface_actions(definition)
    arms = selected_arms(metrics, actions)
    runs = sum(arms, "runs")
    cycle_ms = measured_cycle_ms(metrics)
    training = Map.get(definition, "training", %{})

    if runs > 0 and is_number(cycle_ms) do
      ok = sum(arms, "ok")
      errors = sum(arms, "errors")
      breaches = sum(arms, "budget_breaches")
      total_ms = sum(arms, "total_ms")
      budget_total_ms = Enum.reduce(arms, 0, &(&2 + number(&1, "budget_ms") * number(&1, "runs")))
      budget_ms = Enum.reduce(arms, 0, &(&2 + number(&1, "budget_ms")))
      rubric_count = definition |> Map.get("rubric", @rubric) |> length()
      max_cycles = positive_integer(definition["maxCycles"], 10)
      ring_pistons = measured_ring_pistons(metrics, length(actions))
      success_rate = ok / runs
      budget_rate = 1 - breaches / runs
      xp_per_cycle = round2(rubric_count * success_rate * budget_rate)
      precision = round2(clamp(100 * (1 - total_ms / max(budget_total_ms, 1)), 0, 100))
      robustness = round2(100 * success_rate)
      chance = round2(100 * (errors + breaches) / runs)

      xp_levels =
        for level <- 1..9 do
          cycles = ring_pistons * div(level * (level + 1), 2)
          [round2(xp_per_cycle * cycles), precision, robustness, chance]
        end

      calibrated = %{
        "xp" => Map.get(training, "xp", 0),
        "xpPerCycle" => xp_per_cycle,
        "xpLevels" => xp_levels,
        "upgradesTo" => Map.get(training, "upgradesTo", name <> "-2"),
        "buildSeconds" => ceil(cycle_ms * max_cycles / 1000),
        "energyBudgetMs" => budget_ms,
        "capacitySteps" => length(actions),
        "basis" => %{
          "state" => "measured",
          "measuredAt" => value(metrics, "measured_at") || value(metrics, "measuredAt"),
          "actions" => actions,
          "runs" => runs,
          "ok" => ok,
          "errors" => errors,
          "budgetBreaches" => breaches,
          "armMs" => total_ms,
          "budgetTotalMs" => budget_total_ms,
          "cycleMs" => round2(cycle_ms),
          "ringPistons" => ring_pistons,
          "maxCycles" => max_cycles,
          "rubricCount" => rubric_count,
          "formula" =>
            "xpPerCycle=rubricCount*(ok/runs)*(1-budgetBreaches/runs); buildSeconds=ceil(cycleMs*maxCycles/1000); xpLevels thresholds=xpPerCycle*ringPistons*level*(level+1)/2; precision=100*(1-armMs/budgetTotalMs); robustness=100*ok/runs; chance=100*(errors+budgetBreaches)/runs"
        }
      }

      definition
      |> Map.put("training", calibrated)
      |> Map.put("level", level_for_xp(calibrated["xp"], xp_levels))
    else
      Map.put(definition, "training", awaiting_training(name, training, actions, runs, cycle_ms))
    end
  end

  def calibrate(definition, _metrics), do: definition

  def award(definition, passed, total, metrics \\ nil)

  def award(definition, passed, total, metrics)
      when is_integer(passed) and is_integer(total) and total > 0 do
    definition = if is_map(metrics), do: calibrate(definition, metrics), else: definition
    rubric = Map.get(definition, "rubric", [])
    training = Map.get(definition, "training", %{})
    gained = training["xpPerCycle"]

    cond do
      rubric == [] ->
        {:error, "rubric required before xp"}

      not is_number(gained) ->
        {:error, "measured metrics required before xp"}

      passed < total ->
        {:ok, definition, 0}

      true ->
        xp = round2(Map.get(training, "xp", 0) + gained)

        updated =
          definition
          |> Map.put("training", Map.put(training, "xp", xp))
          |> Map.put("level", level_for_xp(xp, training["xpLevels"] || []))

        {:ok, updated, gained}
    end
  end

  def level_for_xp(xp, xp_levels) when is_number(xp) and is_list(xp_levels) do
    1 + Enum.count(xp_levels, fn [threshold | _] -> xp >= threshold end)
  end

  def can_upgrade?(definition, verdict) do
    training = Map.get(definition, "training", %{})

    first_threshold =
      case training["xpLevels"] do
        [[threshold | _] | _] -> threshold
        _ -> nil
      end

    verdict == "standing" and is_number(first_threshold) and
      Map.get(training, "xp", 0) >= first_threshold and
      is_binary(Map.get(training, "upgradesTo"))
  end

  defp awaiting_training(name, training \\ %{}, actions \\ [], runs \\ 0, cycle_ms \\ nil) do
    %{
      "xp" => Map.get(training, "xp", 0),
      "xpPerCycle" => nil,
      "xpLevels" => [],
      "upgradesTo" => Map.get(training, "upgradesTo", name <> "-2"),
      "buildSeconds" => nil,
      "energyBudgetMs" => nil,
      "capacitySteps" => length(actions),
      "basis" => %{
        "state" => "awaiting_metrics",
        "actions" => actions,
        "runs" => runs,
        "cycleMs" => cycle_ms,
        "formula" => "values stay empty until measured arm runs and cycle time exist"
      }
    }
  end

  defp surface_actions(definition) do
    case definition["surface"] do
      list when is_list(list) ->
        Enum.flat_map(list, fn
          %{"action" => action} when is_binary(action) -> [action]
          _ -> []
        end)

      _ ->
        []
    end
  end

  defp selected_arms(metrics, actions) do
    arms = value(metrics, "arms") || []
    Enum.filter(arms, &(value(&1, "action") in actions))
  end

  defp measured_cycle_ms(metrics) do
    last_ring = value(metrics, "last_ring") || value(metrics, "lastRing")
    wall_ms = last_ring && number(last_ring, "wall_ms")
    pistons = last_ring && number(last_ring, "pistons")

    cond do
      is_number(wall_ms) and wall_ms > 0 and is_number(pistons) and pistons > 0 ->
        wall_ms / pistons

      true ->
        current = value(metrics, "current_ring") || value(metrics, "currentRing") || %{}
        intervals = value(current, "piston_interval_ms") || %{}
        avg = number(intervals, "avg_ms")
        if is_number(avg) and avg > 0, do: avg
    end
  end

  defp measured_ring_pistons(metrics, fallback) do
    last_ring = value(metrics, "last_ring") || value(metrics, "lastRing")
    pistons = last_ring && number(last_ring, "pistons")

    if is_integer(pistons) and pistons > 0,
      do: pistons,
      else: max(fallback, 1)
  end

  defp sum(rows, key), do: Enum.reduce(rows, 0, &(&2 + number(&1, key)))

  defp value(map, key) when is_map(map) do
    Map.get(map, key) || Map.get(map, existing_atom(key))
  end

  defp value(_map, _key), do: nil

  defp existing_atom(key) do
    String.to_existing_atom(key)
  rescue
    ArgumentError -> :__missing__
  end

  defp number(map, key) do
    case value(map, key) do
      value when is_number(value) -> value
      _ -> 0
    end
  end

  defp positive_integer(value, _fallback) when is_integer(value) and value > 0, do: value
  defp positive_integer(_value, fallback), do: fallback
  defp clamp(value, low, high), do: value |> max(low) |> min(high)
  defp round2(value), do: Float.round(value / 1, 2)
end
