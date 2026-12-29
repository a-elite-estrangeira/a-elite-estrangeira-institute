defmodule AEliteEstrangeira.MissionHeartbeat do
  @moduledoc false

  use GenServer

  require Logger

  alias AEliteEstrangeira.FilesystemWatch
  alias AEliteEstrangeira.Microtask

  @default_interval_ms 30_000
  @max_history 20
  @max_consecutive_errors 3
  @state_rel "hooks/state/mission-heartbeat.json"

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def status(server \\ __MODULE__) do
    GenServer.call(server, :status)
  catch
    :exit, _ -> absent()
  end

  def start(server \\ __MODULE__) do
    GenServer.call(server, :start)
  catch
    :exit, _ -> absent()
  end

  def stop(server \\ __MODULE__) do
    GenServer.call(server, :stop)
  catch
    :exit, _ -> absent()
  end

  def tick(server \\ __MODULE__) do
    GenServer.call(server, :tick, 30_000)
  catch
    :exit, _ -> absent()
  end

  def run_ring(server \\ __MODULE__) do
    GenServer.call(server, :run_ring, 60_000)
  catch
    :exit, _ -> absent()
  end

  def mark_delivered(seq, server \\ __MODULE__) when is_integer(seq) do
    GenServer.call(server, {:mark_delivered, seq})
  catch
    :exit, _ -> absent()
  end

  def mark_acknowledged(seq, server \\ __MODULE__) when is_integer(seq) do
    GenServer.call(server, {:mark_acknowledged, seq})
  catch
    :exit, _ -> absent()
  end

  def absent do
    %{
      state: "absent",
      running: false,
      ring: 0,
      piston: 0,
      pistons_per_ring: length(Microtask.catalog()),
      cycles: 0,
      marker: "[CONTINUE]",
      allowed: "read_only",
      known: nil,
      to_discover: nil,
      current_action: nil,
      last_report: nil,
      history: [],
      consecutive_errors: 0,
      interval_ms: nil,
      state_path: @state_rel,
      last_tick_at: nil,
      message: nil,
      message_seq: 0,
      delivery: delivery(0, 0, 0),
      error: "mission heartbeat not running"
    }
  end

  @impl true
  def init(opts) do
    config = Application.get_env(:a_elite_estrangeira, :mission_heartbeat, [])

    interval_ms =
      Keyword.get(opts, :interval_ms, Keyword.get(config, :interval_ms, env_interval()))

    state = %{
      root: Keyword.get(opts, :root) || FilesystemWatch.find_root(),
      runner: Keyword.get(opts, :runner, &Microtask.run/1),
      persist: Keyword.get(opts, :persist, Keyword.get(config, :persist, true)),
      interval_ms: interval_ms,
      running: Keyword.get(opts, :autostart, interval_ms != nil),
      timer: nil,
      ring: 0,
      piston: 0,
      cycles: 0,
      history: [],
      last_report: nil,
      consecutive_errors: 0,
      last_tick_at: nil,
      message: nil,
      message_seq: 0,
      delivered_seq: 0,
      acknowledged_seq: 0,
      error: nil
    }

    state = restore(state)
    {:ok, schedule(state)}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, public(state), state}
  end

  def handle_call(:start, _from, state) do
    state =
      if state.running do
        state
      else
        state
        |> Map.merge(%{running: true, consecutive_errors: 0, error: nil})
        |> announce_start()
      end
      |> schedule()

    persist(state)
    broadcast(state, :start)
    {:reply, public(state), state}
  end

  def handle_call(:stop, _from, state) do
    state = cancel(%{state | running: false})
    persist(state)
    broadcast(state, :stop)
    {:reply, public(state), state}
  end

  def handle_call({:mark_delivered, seq}, _from, state) do
    state =
      if seq > state.delivered_seq and seq <= state.message_seq do
        %{state | delivered_seq: seq}
      else
        state
      end

    persist(state)
    broadcast(state, :delivered)
    {:reply, public(state), state}
  end

  def handle_call({:mark_acknowledged, seq}, _from, state) do
    state =
      if seq > state.acknowledged_seq and seq <= state.delivered_seq do
        %{state | acknowledged_seq: seq}
      else
        state
      end

    persist(state)
    broadcast(state, :acknowledged)
    {:reply, public(state), state}
  end

  def handle_call(:tick, _from, state) do
    state = advance(state)
    {:reply, public(state), state}
  end

  def handle_call(:run_ring, _from, state) do
    remaining = length(Microtask.catalog()) - state.piston

    {state, reports} =
      Enum.reduce(1..remaining, {state, []}, fn _, {acc, reports} ->
        acc = advance(acc, false)
        {acc, reports ++ [acc.last_report]}
      end)

    state = announce_ring(state, reports)
    persist(state)
    broadcast(state, :advance)
    {:reply, public(state), state}
  end

  @impl true
  def handle_info(:heartbeat, state) do
    state =
      if state.running do
        state |> advance() |> schedule()
      else
        %{state | timer: nil}
      end

    {:noreply, state}
  end

  defp advance(state, announce \\ true) do
    arm = Enum.at(Microtask.catalog(), state.piston)
    completed_ring = state.ring
    completed_piston = state.piston

    report =
      try do
        case state.runner.(arm.action) do
          {:ok, report} -> Map.merge(report, %{ok: true, error: nil})
          {:error, reason} -> failed(arm, to_string(reason))
        end
      rescue
        error -> failed(arm, Exception.message(error))
      end
      |> Map.merge(%{
        cycle: state.cycles + 1,
        ring: completed_ring,
        piston: completed_piston,
        known: arm.known,
        to_discover: arm.to_discover,
        allowed: arm.allowed
      })

    piston = state.piston + 1
    ring_complete = piston >= length(Microtask.catalog())

    consecutive_errors = if report.ok, do: 0, else: state.consecutive_errors + 1
    halted = consecutive_errors >= @max_consecutive_errors

    state = %{
      state
      | piston: if(ring_complete, do: 0, else: piston),
        ring: if(ring_complete, do: state.ring + 1, else: state.ring),
        cycles: state.cycles + 1,
        history: Enum.take(state.history ++ [report], -@max_history),
        last_report: report,
        consecutive_errors: consecutive_errors,
        running: state.running and not halted,
        last_tick_at: DateTime.utc_now() |> DateTime.to_iso8601(),
        error:
          if(halted,
            do: "halted outside normal bounds after #{consecutive_errors} consecutive errors",
            else: report.error
          )
    }

    state = if halted, do: cancel(state), else: state

    if announce do
      state = announce_piston(state, report)
      persist(state)
      broadcast(state, :advance)
      state
    else
      persist(state)
      state
    end
  end

  defp announce_start(state) do
    arm = Enum.at(Microtask.catalog(), state.piston)

    message =
      [
        "Mission heartbeat started: the tunnel machine is armed and sending.",
        "Ring #{state.ring + 1}, piston #{state.piston + 1}/#{length(Microtask.catalog())}, cycle #{state.cycles}.",
        "Next arm: #{arm.action} (#{arm.phase}, organ #{arm.organ}, budget #{arm.budget_ms} ms).",
        "Known: #{arm.known}.",
        "To discover: #{arm.to_discover}.",
        "Allowed: read_only. Arms sense and report; the owner approves anything irreversible.",
        "Reply with a short judgment on this report and end with exactly [CONTINUE]."
      ]
      |> Enum.join("\n")

    %{state | message: message, message_seq: state.message_seq + 1}
  end

  defp announce_piston(state, report) do
    message =
      [
        "Mission heartbeat piston report: ring #{report.ring + 1}, piston #{report.piston + 1}/#{length(Microtask.catalog())}, cycle #{report.cycle}.",
        "Arm: #{report.action} (#{report.phase}, organ #{report.organ}) #{if report.ok, do: "ok", else: "failed"} in #{report.ms} ms.",
        "Detail: #{report.detail}",
        "Known: #{report.known}.",
        "To discover: #{report.to_discover}.",
        "Allowed: read_only. Arms sense and report; the owner approves anything irreversible.",
        "Predict: next arm #{report.predict.next_action} (#{report.predict.next_phase}, budget #{report.predict.budget_ms} ms).",
        "Reply with a short judgment on this report and end with exactly [CONTINUE]."
      ]
      |> Enum.join("\n")

    %{state | message: message, message_seq: state.message_seq + 1}
  end

  defp announce_ring(state, reports) do
    lines =
      Enum.map(reports, fn report ->
        "- #{report.action} (#{report.phase}, organ #{report.organ}) #{if report.ok, do: "ok", else: "failed"} in #{report.ms} ms: #{report.detail}"
      end)

    next = Enum.at(Microtask.catalog(), state.piston)

    message =
      ([
         "Mission heartbeat ring report: ring #{state.ring} complete, cycle #{state.cycles}, all #{length(reports)} arms together.",
         "Arms:"
       ] ++
         lines ++
         [
           "Known: #{next.known}.",
           "To discover: #{next.to_discover}.",
           "Allowed: read_only. Arms sense and report; the owner approves anything irreversible.",
           "Predict: next ring starts with #{next.action} (#{next.phase}, budget #{next.budget_ms} ms).",
           "Reply with a short judgment on this report and end with exactly [CONTINUE]."
         ])
      |> Enum.join("\n")

    %{state | message: message, message_seq: state.message_seq + 1}
  end

  defp failed(arm, reason) do
    %{
      action: arm.action,
      ok: false,
      ms: 0,
      phase: arm.phase,
      organ: arm.organ,
      detail: "arm failed: #{reason}",
      predict: Microtask.predict(arm.action),
      error: reason
    }
  end

  defp schedule(%{running: true, interval_ms: interval} = state)
       when is_integer(interval) and interval > 0 do
    state = cancel(state)
    %{state | timer: Process.send_after(self(), :heartbeat, interval)}
  end

  defp schedule(state), do: state

  defp cancel(%{timer: timer} = state) when is_reference(timer) do
    Process.cancel_timer(timer)
    %{state | timer: nil}
  end

  defp cancel(state), do: state

  defp restore(%{persist: true, root: root} = state) when is_binary(root) do
    with {:ok, body} <- File.read(Path.join(root, @state_rel)),
         {:ok, saved} when is_map(saved) <- Jason.decode(body) do
      %{
        state
        | ring: integer(saved["ring"], 0),
          piston: saved["piston"] |> integer(0) |> min(length(Microtask.catalog()) - 1),
          cycles: integer(saved["cycles"], 0),
          message: if(is_binary(saved["message"]), do: saved["message"]),
          message_seq: integer(saved["message_seq"], 0),
          delivered_seq: integer(get_in(saved, ["delivery", "delivered_seq"]), 0),
          acknowledged_seq: integer(get_in(saved, ["delivery", "acknowledged_seq"]), 0)
      }
    else
      _ -> state
    end
  end

  defp restore(state), do: state

  defp persist(%{persist: true, root: root} = state) when is_binary(root) do
    path = Path.join(root, @state_rel)
    File.mkdir_p!(Path.dirname(path))
    tmp = path <> ".tmp"
    File.write!(tmp, Jason.encode!(public(state)) <> "\n")
    File.rename!(tmp, path)
    :ok
  rescue
    error ->
      Logger.warning("mission heartbeat state not persisted: #{Exception.message(error)}")
      :error
  end

  defp persist(_state), do: :ok

  defp broadcast(state, event) do
    Phoenix.PubSub.broadcast(
      AEliteEstrangeira.PubSub,
      "mission-control-backend",
      {:mission_heartbeat, public(state), event}
    )
  rescue
    _ -> :ok
  end

  defp public(state) do
    arm = Enum.at(Microtask.catalog(), state.piston)

    %{
      state: if(state.running, do: "running", else: "stopped"),
      running: state.running,
      ring: state.ring,
      piston: state.piston,
      pistons_per_ring: length(Microtask.catalog()),
      cycles: state.cycles,
      marker: "[CONTINUE]",
      allowed: "read_only",
      known: arm.known,
      to_discover: arm.to_discover,
      current_action: arm.action,
      current_phase: arm.phase,
      current_organ: arm.organ,
      budget_ms: arm.budget_ms,
      last_report: state.last_report,
      history: state.history,
      consecutive_errors: state.consecutive_errors,
      interval_ms: state.interval_ms,
      state_path: @state_rel,
      last_tick_at: state.last_tick_at,
      message: state.message,
      message_seq: state.message_seq,
      delivery: delivery(state.message_seq, state.delivered_seq, state.acknowledged_seq),
      error: state.error
    }
  end

  defp delivery(message_seq, delivered_seq, acknowledged_seq) do
    state =
      cond do
        message_seq == 0 -> "none"
        acknowledged_seq >= message_seq -> "acknowledged_by_muse"
        delivered_seq >= message_seq -> "pushed_to_surface"
        true -> "awaiting_surface"
      end

    %{
      state: state,
      message_seq: message_seq,
      delivered_seq: delivered_seq,
      acknowledged_seq: acknowledged_seq,
      pending_seq: if(message_seq > delivered_seq, do: message_seq)
    }
  end

  defp integer(value, _default) when is_integer(value) and value >= 0, do: value
  defp integer(_value, default), do: default

  defp env_interval do
    case System.get_env("MISSION_HEARTBEAT_INTERVAL_MS") do
      nil ->
        @default_interval_ms

      value ->
        case Integer.parse(value) do
          {interval, ""} when interval > 0 -> interval
          _ -> @default_interval_ms
        end
    end
  end
end
