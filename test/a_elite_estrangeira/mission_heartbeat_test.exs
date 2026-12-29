defmodule AEliteEstrangeira.MissionHeartbeatTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.Microtask
  alias AEliteEstrangeira.MissionHeartbeat
  alias AEliteEstrangeira.SkeletonStore

  defp start_heartbeat(opts \\ []) do
    name = :"mission_heartbeat_#{System.unique_integer([:positive])}"

    {:ok, pid} =
      MissionHeartbeat.start_link(
        Keyword.merge([name: name, interval_ms: nil, persist: false], opts)
      )

    on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid) end)
    name
  end

  test "one piston per tick, in cycle order, known and to discover declared" do
    server = start_heartbeat()
    status = MissionHeartbeat.status(server)
    assert status.state == "stopped"
    assert status.marker == "[CONTINUE]"
    assert status.allowed == "read_only"
    assert status.current_action == "sense_skeleton"
    assert is_binary(status.known) and status.known != ""
    assert is_binary(status.to_discover) and status.to_discover != ""

    status = MissionHeartbeat.tick(server)
    assert status.piston == 1
    assert status.cycles == 1
    assert status.current_action == "collect_filesystem"
    assert status.last_report.action == "sense_skeleton"
    assert status.last_report.ok
  end

  test "run_ring advances until the ring completes and the next ring begins" do
    server = start_heartbeat()
    MissionHeartbeat.tick(server)
    status = MissionHeartbeat.run_ring(server)
    assert status.ring == 1
    assert status.piston == 0
    assert status.cycles == 6
    assert Enum.map(status.history, & &1.action) == Microtask.actions()
    assert status.current_action == "sense_skeleton"
  end

  test "start and stop declare running state without a surface" do
    server = start_heartbeat()
    assert MissionHeartbeat.start(server).running
    assert MissionHeartbeat.stop(server).running == false
  end

  test "three consecutive arm failures halt the machine and declare why" do
    server =
      start_heartbeat(
        autostart: true,
        runner: fn _action -> {:error, "organ absent"} end
      )

    MissionHeartbeat.tick(server)
    MissionHeartbeat.tick(server)
    status = MissionHeartbeat.tick(server)
    assert status.running == false
    assert status.consecutive_errors == 3
    assert status.error =~ "halted outside normal bounds"
    assert status.last_report.ok == false
  end

  test "scanner state persists after every advance and resumes ring and piston" do
    root =
      Path.join(System.tmp_dir!(), "mission-heartbeat-#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)

    server = start_heartbeat(root: root, persist: true)
    MissionHeartbeat.tick(server)
    MissionHeartbeat.tick(server)

    path = Path.join(root, "hooks/state/mission-heartbeat.json")
    assert {:ok, saved} = path |> File.read!() |> Jason.decode()
    assert saved["piston"] == 2
    assert saved["cycles"] == 2
    assert saved["current_action"] == "collect_database"
    assert saved["message"] =~ "collect_filesystem"
    assert saved["delivery"]["state"] == "awaiting_surface"

    resumed = start_heartbeat(root: root, persist: true)
    status = MissionHeartbeat.status(resumed)
    assert status.piston == 2
    assert status.cycles == 2
    assert status.message_seq == 2
    assert status.message =~ "collect_filesystem"
  end

  test "every piston announces a message to Muse with arm and delivery state" do
    server = start_heartbeat()
    status = MissionHeartbeat.tick(server)
    assert status.message_seq == 1
    assert status.message =~ "Mission heartbeat piston report"
    assert status.message =~ "sense_skeleton"
    assert status.message =~ "Known:"
    assert status.message =~ "To discover:"
    assert status.message =~ "Allowed: read_only"
    assert status.message =~ "Predict: next arm collect_filesystem"
    assert status.message =~ "[CONTINUE]"
    assert status.delivery.state == "awaiting_surface"
    assert status.delivery.pending_seq == 1

    status = MissionHeartbeat.mark_delivered(1, server)
    assert status.delivery.state == "pushed_to_surface"
    assert status.delivery.pending_seq == nil

    status = MissionHeartbeat.mark_acknowledged(1, server)
    assert status.delivery.state == "acknowledged_by_muse"
    assert status.delivery.acknowledged_seq == 1
  end

  test "start announces once and run_ring sends one message with every arm together" do
    server = start_heartbeat()
    status = MissionHeartbeat.start(server)
    assert status.message =~ "Mission heartbeat started"
    assert status.message =~ "armed and sending"
    assert status.message_seq == 1
    assert MissionHeartbeat.start(server).message_seq == 1

    status = MissionHeartbeat.run_ring(server)
    assert status.message_seq == 2
    assert status.message =~ "ring 1 complete"
    for action <- Microtask.actions(), do: assert(status.message =~ action)
    assert status.delivery.state == "awaiting_surface"
  end

  test "mission-heartbeat definition exists, slug-named, composed of catalog arms" do
    root = SkeletonStore.root()
    assert root
    path = Path.join([root, "hooks", "definitions", "microtask", "mission-heartbeat.json"])
    assert File.regular?(path)
    definition = path |> File.read!() |> Jason.decode!()
    assert definition["name"] == "mission-heartbeat"
    assert definition["family"] == "microtask"
    assert definition["marker"] == "[CONTINUE]"
    assert definition["known"] =~ "Allowed read-only"
    actions = Enum.map(definition["surface"], & &1["action"])
    assert actions == Microtask.actions()
  end
end
