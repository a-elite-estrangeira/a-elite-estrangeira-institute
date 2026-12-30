defmodule AEliteEstrangeira.FusionTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.Fusion
  alias AEliteEstrangeira.MissionHeartbeat

  defp write_definition(root, family, name, extra) do
    dir = Path.join([root, "hooks", "definitions", family])
    File.mkdir_p!(dir)

    definition =
      Map.merge(
        %{
          "name" => name,
          "family" => family,
          "objective" => "Objective #{name}",
          "known" => "Known #{name}",
          "toDiscover" => "Discover #{name}",
          "marker" => "[CONTINUE]",
          "maxCycles" => 10,
          "surface" => [%{"action" => "sense_skeleton"}, %{"action" => "collect_filesystem"}]
        },
        extra
      )

    File.write!(Path.join(dir, name <> ".json"), Jason.encode!(definition))
  end

  defp start_with(definitions) do
    root = Path.join(System.tmp_dir!(), "fusion-#{System.unique_integer([:positive])}")

    for {family, name, extra} <- definitions do
      write_definition(root, family, name, extra)
    end

    server = :"fusion_#{System.unique_integer([:positive])}"

    {:ok, pid} =
      MissionHeartbeat.start_link(
        name: server,
        interval_ms: nil,
        persist: false,
        root: root,
        improve: false
      )

    on_exit(fn ->
      if Process.alive?(pid), do: GenServer.stop(pid)
      File.rm_rf!(root)
    end)

    {server, root}
  end

  defp cartridge(status, name), do: Enum.find(status.batteries, &(&1.name == name))

  defp preset(order), do: %{"fusion" => %{"target_order" => order, "state" => "collected"}}

  test "powerup table is exact: levels 1-6, cost and increment 1/2/4/8/15/20" do
    {server, _root} = start_with([{"game", "alpha", %{}}, {"game", "beta", %{}}])
    status = MissionHeartbeat.status(server)

    assert status.fusion_chamber.capacity == 2
    assert status.fusion_chamber.occupied == 0
    assert status.fusion_chamber.state == "empty"

    assert status.fusion_chamber.powerups == [
             %{level: 1, cost: 1, order_increment: 1},
             %{level: 2, cost: 2, order_increment: 2},
             %{level: 3, cost: 4, order_increment: 4},
             %{level: 4, cost: 8, order_increment: 8},
             %{level: 5, cost: 15, order_increment: 15},
             %{level: 6, cost: 20, order_increment: 20}
           ]
  end

  test "order comes from measured life: min(life/20, 240), training 2000 x order" do
    {server, _root} = start_with([{"game", "alpha", %{}}, {"game", "beta", %{}}])
    status = MissionHeartbeat.status(server)

    for name <- ["alpha", "beta"] do
      cart = cartridge(status, name)
      assert cart.breeding_order == min(240, max(1, div(cart.stats.life, 20)))
      assert cart.power == cart.breeding_order
      assert cart.training_seconds == 2000 * cart.breeding_order
      refute cart.excluded_from_fusion
    end
  end

  test "tier boundaries: 74/75, 149/150, 219/220, cap 240" do
    definitions =
      for order <- [74, 75, 149, 150, 219, 220, 240, 999] do
        {"game", "tier-#{order}", preset(order)}
      end

    {server, _root} = start_with(definitions)
    status = MissionHeartbeat.status(server)

    assert cartridge(status, "tier-74").tier == 1
    assert cartridge(status, "tier-75").tier == 2
    assert cartridge(status, "tier-149").tier == 2
    assert cartridge(status, "tier-150").tier == 3
    assert cartridge(status, "tier-219").tier == 3
    assert cartridge(status, "tier-220").tier == 4
    assert cartridge(status, "tier-240").tier == 4
    assert cartridge(status, "tier-999").breeding_order == 240
  end

  test "target is parents plus chosen powerup, capped at 240, chamber 2/2 one fusion only" do
    {server, _root} =
      start_with([
        {"game", "big-a", preset(200)},
        {"game", "big-b", preset(100)},
        {"game", "spare", preset(10)}
      ])

    status = MissionHeartbeat.fuse_batteries("big-a", "big-b", 6, server)
    assert status.fusion_chamber.occupied == 2
    assert status.fusion_chamber.target_order == 240
    assert status.fusion_chamber.tier == 4
    assert status.fusion_chamber.powerup_cost == 20
    assert status.fusion_chamber.order_increment == 20
    assert status.fusion_chamber.training_seconds == 480_000
    assert status.message =~ "chamber 2/2"
    assert status.message =~ "[CONTINUE]"

    refused = MissionHeartbeat.fuse_batteries("spare", "big-a", 0, server)
    assert refused.fusion_chamber.name == status.fusion_chamber.name
    assert refused.message_seq == status.message_seq
  end

  test "refusals: same parent, invalid powerup, chained, worker, listed, engine" do
    {server, _root} =
      start_with([
        {"game", "alpha", %{}},
        {"game", "beta", %{}},
        {"game", "chained-one", %{}},
        {"worker", "hand", %{}},
        {"game", "listed", %{"fusion" => %{"excluded" => true}}},
        {"microtask", "mission-heartbeat", %{}}
      ])

    status = MissionHeartbeat.status(server)
    assert cartridge(status, "chained-one").excluded_reason == "chained"
    assert cartridge(status, "hand").excluded_reason == "worker"
    assert cartridge(status, "listed").excluded_reason == "listed"
    assert cartridge(status, "mission-heartbeat").excluded_reason == "engine"

    for {first, second, level} <- [
          {"alpha", "alpha", 0},
          {"alpha", "beta", 7},
          {"alpha", "chained-one", 0},
          {"alpha", "hand", 0},
          {"alpha", "listed", 0},
          {"alpha", "mission-heartbeat", 0},
          {"alpha", "missing", 0}
        ] do
      refused = MissionHeartbeat.fuse_batteries(first, second, level, server)
      assert refused.fusion_chamber.occupied == 0
      assert refused.message_seq == status.message_seq
    end
  end

  test "collect only when ready; speedup cost is ceil(remaining hours); newborn seats with union steps" do
    {server, root} =
      start_with([
        {"game", "ping-x",
         Map.merge(preset(76), %{
           "surface" => [%{"action" => "sense_skeleton"}, %{"action" => "collect_database"}]
         })},
        {"game", "know-x",
         Map.merge(preset(74), %{
           "surface" => [%{"action" => "collect_database"}, %{"action" => "analyze_security"}]
         })}
      ])

    status = MissionHeartbeat.fuse_batteries("ping-x", "know-x", 3, server)
    assert status.fusion_chamber.target_order == 154
    assert status.fusion_chamber.tier == 3
    assert status.fusion_chamber.training_seconds == 308_000

    early = MissionHeartbeat.collect_fusion("ping-x-know-x", server)
    assert early.current_game != "ping-x-know-x"
    assert early.fusion_chamber.state == "training"

    status = MissionHeartbeat.fusion_speedup("ping-x-know-x", server)
    assert status.fusion_chamber.state == "ready"
    assert status.fusion_chamber.speedup_cost == ceil(308_000 / 3600)
    assert status.fusion_chamber.speedup_cost == 86

    status = MissionHeartbeat.collect_fusion("ping-x-know-x", server)
    assert status.current_game == "ping-x-know-x"
    assert status.fusion_chamber.occupied == 0

    newborn = cartridge(status, "ping-x-know-x")
    assert newborn.power == 154
    assert newborn.tier == 3
    assert newborn.fusion_state == "collected"
    assert newborn.steps == ["sense_skeleton", "collect_database", "analyze_security"]

    definition =
      root
      |> Path.join("hooks/definitions/game/ping-x-know-x.json")
      |> File.read!()
      |> Jason.decode!()

    assert definition["fusion"]["parents"] == ["ping-x", "know-x"]
    assert definition["fusion"]["parent_orders"] == [76, 74]
    assert definition["fusion"]["powerup_level"] == 3
    assert definition["fusion"]["state"] == "collected"
  end

  test "no powerup means no increment and no cost" do
    {server, _root} = start_with([{"game", "a-one", preset(30)}, {"game", "b-one", preset(40)}])

    status = MissionHeartbeat.fuse_batteries("a-one", "b-one", 0, server)
    assert status.fusion_chamber.target_order == 70
    assert status.fusion_chamber.tier == 1
    assert status.fusion_chamber.powerup_cost == 0
    assert status.fusion_chamber.order_increment == 0
    assert status.fusion_chamber.training_seconds == 140_000
  end

  test "fusion is universal across kinds, not only cartridges" do
    part = %{
      name: "SOUL.md",
      kind: "part",
      order: Fusion.order_from_life(1532),
      steps: ["sense_skeleton"]
    }

    resident = %{
      name: "resident-a",
      kind: "resident",
      order: 74,
      steps: ["analyze_security", "sense_skeleton"]
    }

    assert {:ok, plan} = Fusion.plan(part, resident, 3)
    assert plan.parent_kinds == ["part", "resident"]
    assert plan.target_order == 154
    assert plan.tier == 3
    assert plan.training_seconds == 308_000
    assert plan.steps == ["sense_skeleton", "analyze_security"]
    assert Fusion.capacity() == 2
    assert "definition" in Fusion.kinds()
    assert "station" in Fusion.kinds()
  end

  test "universal fusion refuses excluded and unknown kinds" do
    engine = %{
      name: "mission-heartbeat",
      kind: "definition",
      order: 100,
      excluded_reason: "engine"
    }

    goal = %{name: "goal-a", kind: "goal", order: 50}

    assert {:error, {:excluded, "mission-heartbeat", "engine"}} = Fusion.plan(engine, goal)

    assert {:error, {:excluded, "x", nil}} =
             Fusion.plan(%{name: "x", kind: "unknown", order: 1}, goal)

    assert {:error, :same_parent} = Fusion.plan(goal, goal)
  end
end
