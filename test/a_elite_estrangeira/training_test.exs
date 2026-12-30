defmodule AEliteEstrangeira.TrainingTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Training

  @actions ~w(sense_skeleton collect_filesystem collect_database process_pressure analyze_security disseminate_tabs)

  defp metrics(overrides \\ %{}) do
    Map.merge(
      %{
        "measured_at" => "2026-12-29T21:21:45Z",
        "arms" => [
          %{
            "action" => "sense_skeleton",
            "runs" => 3,
            "ok" => 3,
            "errors" => 0,
            "total_ms" => 26,
            "budget_ms" => 250,
            "budget_breaches" => 0
          },
          %{
            "action" => "collect_filesystem",
            "runs" => 2,
            "ok" => 2,
            "errors" => 0,
            "total_ms" => 0,
            "budget_ms" => 250,
            "budget_breaches" => 0
          },
          %{
            "action" => "collect_database",
            "runs" => 2,
            "ok" => 2,
            "errors" => 0,
            "total_ms" => 0,
            "budget_ms" => 250,
            "budget_breaches" => 0
          },
          %{
            "action" => "process_pressure",
            "runs" => 2,
            "ok" => 2,
            "errors" => 0,
            "total_ms" => 0,
            "budget_ms" => 100,
            "budget_breaches" => 0
          },
          %{
            "action" => "analyze_security",
            "runs" => 2,
            "ok" => 2,
            "errors" => 0,
            "total_ms" => 0,
            "budget_ms" => 100,
            "budget_breaches" => 0
          },
          %{
            "action" => "disseminate_tabs",
            "runs" => 2,
            "ok" => 2,
            "errors" => 0,
            "total_ms" => 0,
            "budget_ms" => 100,
            "budget_breaches" => 0
          }
        ],
        "last_ring" => %{"wall_ms" => 150_688, "pistons" => 6}
      },
      overrides
    )
  end

  defp definition do
    Training.enrich(
      %{
        "name" => "sample",
        "family" => "magic",
        "objective" => "Prove it",
        "maxCycles" => 10,
        "surface" => Enum.map(@actions, &%{"action" => &1})
      },
      metrics()
    )
  end

  test "every family enriches and values await measured metrics" do
    for family <- Training.families() do
      definition =
        Training.enrich(%{"name" => "sample", "family" => family, "objective" => "Prove it"})

      assert definition["academy"] == family
      assert is_binary(definition["species"])
      assert definition["level"] == 1
      assert length(definition["rubric"]) == 5
      assert definition["training"]["basis"]["state"] == "awaiting_metrics"
      assert definition["training"]["xpPerCycle"] == nil
      assert definition["training"]["buildSeconds"] == nil
      assert definition["strategy"]["leaveAlive"] == true
    end
  end

  test "values are calculated from measured arm and ring metrics" do
    training = definition()["training"]

    assert training["xpPerCycle"] == 5.0
    assert training["buildSeconds"] == 252
    assert training["energyBudgetMs"] == 1050
    assert training["capacitySteps"] == 6
    assert hd(training["xpLevels"]) == [30.0, 98.89, 100.0, 0.0]
    assert Enum.at(training["xpLevels"], 1) == [90.0, 98.89, 100.0, 0.0]
    assert training["basis"]["runs"] == 13
    assert training["basis"]["cycleMs"] == 25_114.67
  end

  test "continuous recalibration changes values when metrics change" do
    changed =
      metrics(%{
        "arms" => [
          %{
            "action" => "sense_skeleton",
            "runs" => 4,
            "ok" => 3,
            "errors" => 1,
            "total_ms" => 300,
            "budget_ms" => 250,
            "budget_breaches" => 1
          }
        ],
        "last_ring" => %{"wall_ms" => 60_000, "pistons" => 6}
      })

    training = definition() |> Training.calibrate(changed) |> Map.get("training")

    assert training["xpPerCycle"] == 2.81
    assert training["buildSeconds"] == 100
    assert hd(training["xpLevels"]) == [16.86, 70.0, 75.0, 50.0]
  end

  test "xp only with full rubric and measured metrics" do
    definition = definition()

    assert {:ok, ^definition, 0} = Training.award(definition, 0, 5)

    assert {:error, "measured metrics required before xp"} =
             Training.enrich(%{
               "name" => "sample",
               "family" => "magic",
               "objective" => "Prove it"
             })
             |> Training.award(5, 5)

    trained =
      Enum.reduce(1..6, definition, fn _, current ->
        {:ok, next, 5.0} = Training.award(current, 5, 5, metrics())
        next
      end)

    assert trained["training"]["xp"] == 30.0
    assert trained["level"] == 2
    assert Training.can_upgrade?(trained, "standing")
    refute Training.can_upgrade?(trained, "disproven")
    assert {:error, _} = Training.award(%{}, 5, 5)
  end

  test "all shipped definitions carry measured or awaiting training basis" do
    root = Path.expand("../../hooks/definitions", __DIR__)

    files =
      root
      |> Path.join("**/*.json")
      |> Path.wildcard()

    assert length(files) >= 15

    for file <- files do
      definition = file |> File.read!() |> Jason.decode!()
      training = definition["training"]
      assert definition["academy"] == definition["family"], file
      assert is_binary(definition["species"]), file
      assert length(definition["rubric"]) >= 5, file
      assert training["basis"]["state"] in ["measured", "awaiting_metrics"], file
      refute training["buildSeconds"] == 1800, file
      refute hd(training["xpLevels"] ++ [nil]) == [5, 2, 20, 50], file
      assert definition["strategy"]["doNotPullBoss"] == true, file
    end
  end

  test "geometry is declared from surface and measured from metrics" do
    awaiting =
      Training.enrich(%{
        "name" => "sample",
        "family" => "magic",
        "objective" => "Prove it",
        "surface" => Enum.map(@actions, &%{"action" => &1})
      })

    assert awaiting["geometry"]["range"] ==
             ~w(skeleton filesystem database pressure security tabs)

    assert awaiting["geometry"]["minDistance"] == 3
    assert awaiting["geometry"]["population"] == 6
    assert awaiting["geometry"]["velocityMsPerArm"] == nil
    assert awaiting["geometry"]["bestAgainst"] == []

    measured = definition()["geometry"]
    assert measured["velocityMsPerArm"] == 2.0
    assert measured["intervalMs"] == 25_114.67
    assert hd(measured["bestAgainst"])["multiplier"] == 1.0
  end

  test "shadow selector gates first, scores measured, records divergence" do
    strong = definition()

    weak =
      Training.enrich(
        %{
          "name" => "weak",
          "family" => "magic",
          "objective" => "Prove it",
          "surface" => [%{"action" => "sense_skeleton"}]
        },
        metrics()
      )

    out_of_range =
      Training.enrich(%{
        "name" => "blind",
        "family" => "surface",
        "objective" => "Prove it",
        "surface" => [%{"action" => "open_surface"}]
      })

    shadow = Training.shadow_select([weak, strong, out_of_range], "skeleton", "weak")

    assert shadow["mode"] == "shadow"
    assert shadow["chosen"] == "sample"
    assert shadow["diverged"] == true
    assert [%{"name" => "blind", "reason" => reason}] = shadow["refused"]
    assert reason =~ "range does not cover"
    assert length(shadow["scores"]) == 2
    assert hd(shadow["scores"])["coverage"] != []
  end

  test "shadow exact tie keeps current instead of load order" do
    current = definition()
    twin = %{definition() | "name" => "twin"}

    shadow = Training.shadow_select([twin, current], "tabs", "sample")

    assert shadow["chosen"] == "sample"
    assert shadow["diverged"] == false
  end

  test "bestAgainst clean rate discounts budget breaches" do
    arms =
      Enum.map(metrics()["arms"], fn arm ->
        if arm["action"] == "sense_skeleton",
          do: %{arm | "budget_breaches" => 3},
          else: arm
      end)

    measured =
      Training.enrich(
        %{
          "name" => "sample",
          "family" => "magic",
          "objective" => "Prove it",
          "surface" => Enum.map(@actions, &%{"action" => &1})
        },
        metrics(%{"arms" => arms})
      )

    skeleton =
      Enum.find(measured["geometry"]["bestAgainst"], &(&1["class"] == "skeleton"))

    assert skeleton["budgetBreaches"] == 3
    assert skeleton["cleanRate"] == 0.0
    assert skeleton["multiplier"] == 0.0
  end
end
