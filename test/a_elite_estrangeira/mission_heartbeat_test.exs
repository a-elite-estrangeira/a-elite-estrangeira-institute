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

  test "metrics measure ring wall time and messages superseded while surface is closed" do
    server = start_heartbeat()
    MissionHeartbeat.start(server)
    status = MissionHeartbeat.run_ring(server)
    assert status.metrics.last_ring.ring == 1
    assert status.metrics.last_ring.wall_ms >= status.metrics.last_ring.arm_ms_total
    assert status.metrics.last_ring.idle_ms >= 0
    assert status.metrics.last_ring.pistons == 6
    assert status.metrics.delivery.generated == 2
    assert status.metrics.delivery.superseded_undelivered == 1
    assert status.metrics.delivery.pending_age_ms >= 0
    assert Enum.all?(status.metrics.arms, &(&1.runs == 1))

    status = MissionHeartbeat.mark_delivered(status.message_seq, server)
    assert status.metrics.delivery.delivered == 2
    assert status.metrics.delivery.last_delivery_lag_ms >= 0
    status = MissionHeartbeat.mark_acknowledged(status.message_seq, server)
    assert status.metrics.delivery.acknowledged == 2
    assert status.metrics.delivery.last_ack_lag_ms >= 0
  end

  test "run_to_ring stops by itself at the target ring with metrics for every ring" do
    server = start_heartbeat(interval_ms: 1)
    status = MissionHeartbeat.run_to_ring(3, server)
    assert status.target_ring == 3
    assert status.running

    status =
      Enum.reduce_while(1..200, status, fn _, _acc ->
        Process.sleep(10)
        current = MissionHeartbeat.status(server)
        if current.state == "completed", do: {:halt, current}, else: {:cont, current}
      end)

    assert status.state == "completed"
    assert status.running == false
    assert status.ring == 3
    assert status.cycles == 18
    assert Enum.map(status.metrics.rings, & &1.ring) == [1, 2, 3]
    assert status.metrics.delivery.superseded_undelivered == 17
  end

  test "message path is deterministic: ten passes, curve turn, station advances" do
    assert MissionHeartbeat.path_at(1).path == 1
    assert MissionHeartbeat.path_at(10).pass == 10
    assert MissionHeartbeat.path_at(10).specialization_station == 1
    turned = MissionHeartbeat.path_at(11)
    assert turned.path == 2
    assert turned.pass == 1
    assert turned.turned
    assert turned.heading_degrees == 137
    assert turned.specialization_station == 2
    assert turned.next_turn_cycle == 21
    assert MissionHeartbeat.path_at(21).heading_degrees == 274
    assert MissionHeartbeat.path_at(21).specialization_station == 3
    assert MissionHeartbeat.path_at(431).specialization_station == 1
    assert MissionHeartbeat.path_at(431).specialization_lap == 2
    assert MissionHeartbeat.path_at(11) == turned
  end

  test "piston messages change path after ten cycles and keep the marker" do
    runner = fn action ->
      arm = Microtask.arm(action)

      {:ok,
       %{
         action: action,
         ms: 0,
         phase: arm.phase,
         organ: arm.organ,
         detail: "fixed detail",
         predict: Microtask.predict(action)
       }}
    end

    server = start_heartbeat(runner: runner)
    messages = for _ <- 1..21, do: MissionHeartbeat.tick(server).message
    assert Enum.at(messages, 0) =~ "Path 1, pass 1/10, heading 0 degrees"
    assert Enum.at(messages, 0) =~ "Specialization station 1/43, lap 1"
    refute Enum.at(messages, 0) =~ "Curve turn"
    assert Enum.at(messages, 0) =~ "Hypothesis for this path: the skeleton organ"
    assert Enum.at(messages, 9) =~ "Path 1, pass 10/10"
    assert Enum.at(messages, 9) =~ "give the path verdict"
    assert Enum.at(messages, 10) =~ "the filesystem_watch organ"
    assert Enum.at(messages, 10) =~ "Curve turn: the previous path completed 10 passes"
    assert Enum.at(messages, 10) =~ "Path 2, pass 1/10, heading 137 degrees"
    assert Enum.at(messages, 10) =~ "Specialization station 2/43, lap 1"
    assert Enum.at(messages, 20) =~ "Path 3, pass 1/10, heading 274 degrees"
    assert Enum.all?(messages, &String.ends_with?(&1, "[CONTINUE]."))
    status = MissionHeartbeat.status(server)
    assert status.path.path == 3
    assert status.path.pass == 2
    assert status.last_report.path.specialization_station == 3
  end

  test "emergency stop latches, blocks every advance, reset never restarts" do
    server = start_heartbeat(autostart: true)
    MissionHeartbeat.tick(server)
    status = MissionHeartbeat.emergency_stop("ask_ai", server)
    assert status.state == "emergency_stopped"
    assert status.running == false
    assert status.emergency.latched
    assert status.emergency.source == "ask_ai"
    assert status.emergency.count == 1
    assert status.message =~ "EMERGENCY STOP latched by ask_ai"
    assert String.ends_with?(status.message, "[STOP].")
    cycles = status.cycles

    for status <- [
          MissionHeartbeat.start(server),
          MissionHeartbeat.tick(server),
          MissionHeartbeat.run_ring(server),
          MissionHeartbeat.run_to_ring(99, server)
        ] do
      assert status.state == "emergency_stopped"
      assert status.running == false
      assert status.cycles == cycles
    end

    status = MissionHeartbeat.emergency_stop("ask_ai", server)
    assert status.emergency.count == 1

    assert Enum.map(status.notices, & &1.kind) == ["pre_stop", "emergency_stop"]
    assert hd(status.notices).message =~ "PRE-STOP WARNING"
    assert String.ends_with?(hd(status.notices).message, "[PRE-STOP].")
    assert List.last(status.notices).seq == hd(status.notices).seq + 1

    status = MissionHeartbeat.emergency_reset_request("ask_ai", server)
    assert status.state == "emergency_stopped"
    assert status.emergency.latched
    assert status.emergency.reset_pending
    assert status.message =~ "SURE?"
    assert String.ends_with?(status.message, "[SURE?].")
    assert List.last(status.notices).kind == "emergency_reset_request"

    status = MissionHeartbeat.emergency_reset("ask_ai", server)
    assert status.state == "stopped"
    assert status.running == false
    assert status.emergency.latched == false
    assert status.emergency.reset_pending == false
    assert String.ends_with?(status.message, "[RESET].")

    assert Enum.map(status.notices, & &1.kind) == [
             "pre_stop",
             "emergency_stop",
             "emergency_reset_request",
             "emergency_reset"
           ]

    assert MissionHeartbeat.start(server).running
  end

  test "yellow pause holds place without latching, green continue resumes same cycle" do
    server = start_heartbeat(autostart: true)
    MissionHeartbeat.tick(server)
    status = MissionHeartbeat.pause(server)
    assert status.state == "paused"
    assert status.paused
    assert status.running == false
    assert status.emergency.latched == false
    assert status.cycles == 1
    assert String.ends_with?(status.message, "[PAUSE].")
    assert Enum.map(status.notices, & &1.kind) == ["pre_pause", "pause"]
    assert hd(status.notices).message =~ "PRE-PAUSE WARNING"
    assert String.ends_with?(hd(status.notices).message, "[PRE-PAUSE].")
    assert List.last(status.notices).seq == hd(status.notices).seq + 1

    for status <- [
          MissionHeartbeat.tick(server),
          MissionHeartbeat.run_ring(server),
          MissionHeartbeat.run_to_ring(99, server),
          MissionHeartbeat.pause(server)
        ] do
      assert status.state == "paused"
      assert status.cycles == 1
    end

    status = MissionHeartbeat.start(server)
    assert status.state == "running"
    assert status.paused == false
    assert status.running
    assert status.message =~ "resumed"
    assert MissionHeartbeat.tick(server).cycles == 2
  end

  test "pause survives restart, red stop latches from paused, green never overrides latch" do
    root =
      Path.join(
        System.tmp_dir!(),
        "mission-heartbeat-pause-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)

    server = start_heartbeat(root: root, persist: true, autostart: true)
    MissionHeartbeat.tick(server)
    MissionHeartbeat.pause(server)

    resumed = start_heartbeat(root: root, persist: true, autostart: true)
    status = MissionHeartbeat.status(resumed)
    assert status.state == "paused"
    assert status.running == false
    assert status.cycles == 1
    assert MissionHeartbeat.tick(resumed).cycles == 1

    status = MissionHeartbeat.emergency_stop("ask_ai", resumed)
    assert status.state == "emergency_stopped"
    assert status.paused == false
    assert MissionHeartbeat.start(resumed).state == "emergency_stopped"
  end

  test "latched emergency stop survives restart and does not resume by itself" do
    root =
      Path.join(
        System.tmp_dir!(),
        "mission-heartbeat-estop-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)

    server = start_heartbeat(root: root, persist: true, autostart: true)
    MissionHeartbeat.tick(server)
    MissionHeartbeat.emergency_stop("ask_ai", server)

    resumed = start_heartbeat(root: root, persist: true, autostart: true)
    status = MissionHeartbeat.status(resumed)
    assert status.state == "emergency_stopped"
    assert status.running == false
    assert status.emergency.latched
    assert status.cycles == 1
    assert MissionHeartbeat.tick(resumed).cycles == 1
  end

  test "pause, plain stop and SURE reset each send two ordered outputs" do
    Phoenix.PubSub.subscribe(AEliteEstrangeira.PubSub, "mission-control-backend")
    server = start_heartbeat(autostart: true)
    MissionHeartbeat.tick(server)

    MissionHeartbeat.pause(server)
    assert_receive {:mission_heartbeat, %{message: pre_pause}, :pre_pause}
    assert pre_pause =~ "PRE-PAUSE WARNING"
    assert_receive {:mission_heartbeat, %{message: paused}, :pause}
    assert String.ends_with?(paused, "[PAUSE].")

    MissionHeartbeat.start(server)
    assert_receive {:mission_heartbeat, _started, :start}

    status = MissionHeartbeat.stop(server)
    assert_receive {:mission_heartbeat, %{message: pre_stop}, :pre_stop}
    assert pre_stop =~ "PRE-STOP WARNING"
    assert_receive {:mission_heartbeat, %{message: stopped}, :stop}
    assert String.ends_with?(stopped, "[STOP].")
    assert Enum.map(status.notices, & &1.kind) == ["pre_pause", "pause", "pre_stop", "stop"]
  end

  test "direct reset still sends SURE first and reset second, recorded across restart" do
    root =
      Path.join(System.tmp_dir!(), "mission-heartbeat-sure-#{System.unique_integer([:positive])}")

    File.mkdir_p!(root)
    on_exit(fn -> File.rm_rf!(root) end)

    server = start_heartbeat(root: root, persist: true, autostart: true)
    MissionHeartbeat.tick(server)
    MissionHeartbeat.emergency_stop("ask_ai", server)
    status = MissionHeartbeat.emergency_reset_request("ask_ai", server)
    assert status.emergency.reset_pending

    resumed = start_heartbeat(root: root, persist: true, autostart: true)
    status = MissionHeartbeat.status(resumed)
    assert status.emergency.latched
    assert status.emergency.reset_pending
    assert Enum.map(status.notices, & &1.kind) == [
             "pre_stop",
             "emergency_stop",
             "emergency_reset_request"
           ]

    status = MissionHeartbeat.emergency_reset("ask_ai", resumed)
    assert status.emergency.latched == false
    assert List.last(status.notices).kind == "emergency_reset"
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
