defmodule AEliteEstrangeira.MissionHeartbeat do
  @moduledoc false

  use GenServer

  require Logger

  alias AEliteEstrangeira.CodeImprovement
  alias AEliteEstrangeira.FilesystemWatch
  alias AEliteEstrangeira.Microtask

  @default_interval_ms 30_000
  @max_history 20
  @max_consecutive_errors 3
  @passes_per_path 10
  @specialization_stations 43
  @curve_turn_degrees 137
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

  def pause(server \\ __MODULE__) do
    GenServer.call(server, :pause)
  catch
    :exit, _ -> absent()
  end

  def emergency_stop(source \\ "owner", server \\ __MODULE__) when is_binary(source) do
    GenServer.call(server, {:emergency_stop, source})
  catch
    :exit, _ -> absent()
  end

  def emergency_reset_request(source \\ "owner", server \\ __MODULE__)
      when is_binary(source) do
    GenServer.call(server, {:emergency_reset_request, source})
  catch
    :exit, _ -> absent()
  end

  def emergency_reset(source \\ "owner", server \\ __MODULE__)

  def emergency_reset(server, __MODULE__) when is_atom(server) do
    emergency_reset("owner", server)
  end

  def emergency_reset(source, server) when is_binary(source) do
    GenServer.call(server, {:emergency_reset, source})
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

  def run_to_ring(target_ring, server \\ __MODULE__)
      when is_integer(target_ring) and target_ring > 0 do
    GenServer.call(server, {:run_to_ring, target_ring}, 30_000)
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
      last_improvement: nil,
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
      target_ring: nil,
      path: path_at(1),
      delivery: delivery(0, 0, 0),
      emergency: emergency_public(%{}),
      notices: [],
      last_notice: nil,
      paused: false,
      paused_at: nil,
      metrics: empty_metrics(),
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
      running: Keyword.get(opts, :autostart, not is_nil(interval_ms)),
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
      target_ring: Keyword.get(opts, :target_ring),
      ring_started_at: nil,
      ring_started_mono: nil,
      ring_arm_ms: 0,
      ring_errors: 0,
      ring_intervals: [],
      ring_resumed: false,
      ring_history: [],
      last_piston_mono: nil,
      message_generated_at: nil,
      message_generated_mono: nil,
      superseded_undelivered: 0,
      superseded_unacknowledged: 0,
      delivered_count: 0,
      acknowledged_count: 0,
      last_delivery_lag_ms: nil,
      max_delivery_lag_ms: nil,
      last_ack_lag_ms: nil,
      max_ack_lag_ms: nil,
      arm_stats: %{},
      improve:
        Keyword.get(
          opts,
          :improve,
          Keyword.get(
            config,
            :improve,
            Keyword.get(opts, :persist, Keyword.get(config, :persist, true))
          )
        ),
      last_improvement: nil,
      emergency_latched: false,
      emergency_at: nil,
      emergency_source: nil,
      emergency_count: 0,
      emergency_reset_pending: false,
      emergency_reset_requested_at: nil,
      emergency_reset_source: nil,
      notices: [],
      paused: false,
      paused_at: nil,
      error: nil
    }

    state = restore(state)

    state =
      if state.emergency_latched or state.paused,
        do: cancel(%{state | running: false}),
        else: state

    {:ok, schedule(state)}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, public(state), state}
  end

  def handle_call(:start, _from, state) do
    state =
      cond do
        state.emergency_latched ->
          cancel(%{state | running: false})

        state.running and not state.paused ->
          state

        true ->
          resumed = state.paused

          state
          |> Map.merge(%{
            running: true,
            paused: false,
            paused_at: nil,
            consecutive_errors: 0,
            error: nil,
            target_ring:
              if(state.target_ring && state.ring >= state.target_ring,
                do: nil,
                else: state.target_ring
              )
          })
          |> announce_start(resumed)
      end
      |> schedule()

    persist(state)
    broadcast(state, :start)
    {:reply, public(state), state}
  end

  def handle_call({:emergency_stop, source}, _from, state) do
    state =
      if state.emergency_latched do
        state = cancel(%{state | running: false, target_ring: nil})
        persist(state)
        broadcast(state, :status)
        state
      else
        state =
          state
          |> cancel()
          |> Map.merge(%{running: false, target_ring: nil})
          |> announce_pre_stop(source)

        persist(state)
        broadcast(state, :pre_stop)

        state =
          state
          |> Map.merge(%{
            running: false,
            target_ring: nil,
            emergency_latched: true,
            emergency_at: DateTime.utc_now() |> DateTime.to_iso8601(),
            emergency_source: source,
            emergency_count: state.emergency_count + 1,
            emergency_reset_pending: false,
            emergency_reset_requested_at: nil,
            emergency_reset_source: nil,
            paused: false,
            paused_at: nil,
            error:
              "emergency stop latched by #{source}; reset is deliberate and separate from start"
          })
          |> cancel()
          |> announce_emergency_stop()

        persist(state)
        broadcast(state, :emergency_stop)
        state
      end

    {:reply, public(state), state}
  end

  def handle_call({:emergency_reset_request, source}, _from, state) do
    state =
      if state.emergency_latched and not state.emergency_reset_pending do
        state =
          state
          |> Map.merge(%{
            running: false,
            emergency_reset_pending: true,
            emergency_reset_requested_at: DateTime.utc_now() |> DateTime.to_iso8601(),
            emergency_reset_source: source
          })
          |> cancel()
          |> announce_reset_sure(source)

        persist(state)
        broadcast(state, :emergency_reset_request)
        state
      else
        state = cancel(%{state | running: false})
        persist(state)
        broadcast(state, :status)
        state
      end

    {:reply, public(state), state}
  end

  def handle_call({:emergency_reset, source}, _from, state) do
    state =
      if state.emergency_latched do
        state =
          if state.emergency_reset_pending do
            state
          else
            state =
              state
              |> Map.merge(%{
                running: false,
                emergency_reset_pending: true,
                emergency_reset_requested_at: DateTime.utc_now() |> DateTime.to_iso8601(),
                emergency_reset_source: source
              })
              |> cancel()
              |> announce_reset_sure(source)

            persist(state)
            broadcast(state, :emergency_reset_request)
            state
          end

        state =
          cancel(%{
            state
            | running: false,
              emergency_latched: false,
              emergency_at: nil,
              emergency_source: nil,
              emergency_reset_pending: false,
              emergency_reset_requested_at: nil,
              emergency_reset_source: nil,
              paused: false,
              paused_at: nil,
              error: nil
          })
          |> announce_emergency_reset(source)

        persist(state)
        broadcast(state, :emergency_reset)
        state
      else
        state = cancel(%{state | running: false})
        persist(state)
        broadcast(state, :status)
        state
      end

    {:reply, public(state), state}
  end

  def handle_call(:stop, _from, state) do
    state =
      if state.running or state.paused do
        state =
          state
          |> cancel()
          |> Map.merge(%{running: false})
          |> announce_pre_plain_stop()

        persist(state)
        broadcast(state, :pre_stop)

        state =
          state
          |> cancel()
          |> Map.merge(%{running: false, paused: false, paused_at: nil})
          |> announce_plain_stop()

        persist(state)
        broadcast(state, :stop)
        state
      else
        state = cancel(%{state | running: false, paused: false, paused_at: nil})
        persist(state)
        broadcast(state, :stop)
        state
      end

    {:reply, public(state), state}
  end

  def handle_call(:pause, _from, state) do
    was_paused = state.paused

    state =
      cond do
        state.emergency_latched ->
          cancel(%{state | running: false, paused: false, paused_at: nil})

        state.paused ->
          cancel(%{state | running: false})

        state.running ->
          warned =
            state
            |> cancel()
            |> Map.merge(%{running: false})
            |> announce_pre_pause()

          persist(warned)
          broadcast(warned, :pre_pause)

          warned
          |> Map.merge(%{
            running: false,
            paused: true,
            paused_at: DateTime.utc_now() |> DateTime.to_iso8601()
          })
          |> cancel()
          |> announce_pause()

        true ->
          state
      end

    persist(state)
    broadcast(state, if(state.paused and not was_paused, do: :pause, else: :status))
    {:reply, public(state), state}
  end

  def handle_call({:mark_delivered, seq}, _from, state) do
    state =
      if seq > state.delivered_seq and seq <= state.message_seq do
        lag = lag_ms(state, seq)

        %{
          state
          | delivered_seq: seq,
            delivered_count: state.delivered_count + (seq - state.delivered_seq),
            last_delivery_lag_ms: lag || state.last_delivery_lag_ms,
            max_delivery_lag_ms: max_lag(state.max_delivery_lag_ms, lag)
        }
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
        lag = lag_ms(state, seq)

        %{
          state
          | acknowledged_seq: seq,
            acknowledged_count: state.acknowledged_count + (seq - state.acknowledged_seq),
            last_ack_lag_ms: lag || state.last_ack_lag_ms,
            max_ack_lag_ms: max_lag(state.max_ack_lag_ms, lag)
        }
      else
        state
      end

    persist(state)
    broadcast(state, :acknowledged)
    {:reply, public(state), state}
  end

  def handle_call({:run_to_ring, target_ring}, _from, state) do
    state =
      cond do
        state.emergency_latched ->
          cancel(%{state | running: false})

        state.paused ->
          cancel(%{state | running: false})

        state.ring >= target_ring ->
          %{state | target_ring: target_ring, running: false} |> cancel()

        true ->
          state =
            if state.running do
              %{state | target_ring: target_ring}
            else
              %{
                state
                | target_ring: target_ring,
                  running: true,
                  consecutive_errors: 0,
                  error: nil
              }
              |> announce_start()
            end

          schedule(state)
      end

    persist(state)
    broadcast(state, :start)
    {:reply, public(state), state}
  end

  def handle_call(:tick, _from, state) do
    state =
      if state.emergency_latched or state.paused,
        do: cancel(%{state | running: false}),
        else: advance(state)

    {:reply, public(state), state}
  end

  def handle_call(:run_ring, _from, state) when state.emergency_latched do
    state = cancel(%{state | running: false})
    persist(state)
    {:reply, public(state), state}
  end

  def handle_call(:run_ring, _from, state) when state.paused do
    state = cancel(%{state | running: false})
    persist(state)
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
      if state.running and not state.emergency_latched and not state.paused do
        state |> advance() |> schedule()
      else
        %{
          state
          | timer: nil,
            running: state.running and not state.emergency_latched and not state.paused
        }
      end

    {:noreply, state}
  end

  defp advance(state, announce \\ true) do
    arm = Enum.at(Microtask.catalog(), state.piston)
    completed_ring = state.ring
    completed_piston = state.piston
    started_mono = System.monotonic_time(:millisecond)
    started_at = DateTime.utc_now()

    state =
      if completed_piston == 0 do
        %{
          state
          | ring_started_at: DateTime.to_iso8601(started_at),
            ring_started_mono: started_mono,
            ring_arm_ms: 0,
            ring_errors: 0,
            ring_intervals: []
        }
      else
        state
      end

    interval_ms =
      if state.last_piston_mono, do: started_mono - state.last_piston_mono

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
        allowed: arm.allowed,
        started_at: DateTime.to_iso8601(started_at),
        completed_at: DateTime.utc_now() |> DateTime.to_iso8601(),
        interval_ms: interval_ms,
        budget_ms: arm.budget_ms,
        budget_breach: false,
        path: path_at(state.cycles + 1)
      })

    completed_mono = System.monotonic_time(:millisecond)
    report = %{report | budget_breach: report.ms > arm.budget_ms}
    piston = state.piston + 1
    ring_complete = piston >= length(Microtask.catalog())
    ring_arm_ms = state.ring_arm_ms + report.ms
    ring_errors = state.ring_errors + if(report.ok, do: 0, else: 1)

    ring_intervals =
      if interval_ms, do: state.ring_intervals ++ [interval_ms], else: state.ring_intervals

    ring_metric =
      if ring_complete and state.ring_started_mono do
        wall_ms = completed_mono - state.ring_started_mono

        %{
          ring: completed_ring + 1,
          started_at: state.ring_started_at,
          completed_at: report.completed_at,
          wall_ms: wall_ms,
          arm_ms_total: ring_arm_ms,
          idle_ms: max(wall_ms - ring_arm_ms, 0),
          pistons: length(Microtask.catalog()),
          errors: ring_errors,
          piston_interval_ms: interval_stats(ring_intervals),
          includes_downtime: state.ring_resumed
        }
      end

    report = if ring_metric, do: Map.put(report, :ring_timing, ring_metric), else: report

    target_reached =
      ring_complete and not is_nil(state.target_ring) and completed_ring + 1 >= state.target_ring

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
        running: state.running and not halted and not target_reached,
        ring_started_at: if(ring_complete, do: nil, else: state.ring_started_at),
        ring_started_mono: if(ring_complete, do: nil, else: state.ring_started_mono),
        ring_arm_ms: if(ring_complete, do: 0, else: ring_arm_ms),
        ring_errors: if(ring_complete, do: 0, else: ring_errors),
        ring_intervals: if(ring_complete, do: [], else: ring_intervals),
        ring_resumed: if(ring_complete, do: false, else: state.ring_resumed),
        ring_history:
          if(ring_metric,
            do: Enum.take(state.ring_history ++ [ring_metric], -20),
            else: state.ring_history
          ),
        last_piston_mono: completed_mono,
        arm_stats: record_arm(state.arm_stats, report),
        last_tick_at: DateTime.utc_now() |> DateTime.to_iso8601(),
        error:
          if(halted,
            do: "halted outside normal bounds after #{consecutive_errors} consecutive errors",
            else: report.error
          )
    }

    state =
      if state.improve and report.path.pass == report.path.passes_per_path and
           is_binary(state.root) do
        %{state | last_improvement: CodeImprovement.run(state.root, report.path)}
      else
        state
      end

    state = if halted or target_reached, do: cancel(state), else: state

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

  defp put_message(state, message, kind, source \\ "owner") do
    seq = state.message_seq + 1
    at = DateTime.utc_now() |> DateTime.to_iso8601()
    path = path_at(state.cycles + 1)

    notice = %{
      seq: seq,
      kind: kind,
      at: at,
      source: source,
      ring: state.ring + 1,
      piston: state.piston + 1,
      pistons_per_ring: length(Microtask.catalog()),
      cycles: state.cycles,
      path: path.path,
      pass: path.pass,
      specialization_station: path.specialization_station,
      state_path: @state_rel,
      message: message
    }

    state
    |> supersede()
    |> Map.merge(%{
      message: message,
      message_seq: seq,
      message_generated_at: at,
      message_generated_mono: System.monotonic_time(:millisecond),
      notices: Enum.take(state.notices ++ [notice], -50)
    })
  end

  defp place_line(state) do
    path = path_at(state.cycles + 1)

    "Place held and recorded in #{@state_rel}: ring #{state.ring + 1}, " <>
      "piston #{state.piston + 1}/#{length(Microtask.catalog())}, " <>
      "cycle #{state.cycles}, path #{path.path} pass #{path.pass}/" <>
      "#{path.passes_per_path}, specialization station " <>
      "#{path.specialization_station}/#{path.specialization_stations}. " <>
      "Nothing is lost: the next start resumes from this same place."
  end

  defp announce_pre_pause(state) do
    message =
      [
        "PRE-PAUSE WARNING: the owner is about to pause the tunnel machine.",
        place_line(state),
        "This warning is sent and recorded before the pause, so the run is never lost. The pause message follows next.",
        "Reply with a short judgment on this warning and end with exactly [PRE-PAUSE]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "pre_pause")
  end

  defp announce_pre_stop(state, source) do
    message =
      [
        "PRE-STOP WARNING: #{source} is about to latch the emergency stop.",
        place_line(state),
        "This warning is sent and recorded before the stop, so the run is never lost. The latched stop message follows next; do not continue the run.",
        "Reply with a short judgment on this warning and end with exactly [PRE-STOP]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "pre_stop", source)
  end

  defp announce_pre_plain_stop(state) do
    message =
      [
        "PRE-STOP WARNING: the owner is about to stop the tunnel machine.",
        place_line(state),
        "This warning is sent and recorded before the stop, so the run is never lost. The stopped message follows next.",
        "Reply with a short judgment on this warning and end with exactly [PRE-STOP]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "pre_stop")
  end

  defp announce_plain_stop(state) do
    message =
      [
        "Mission heartbeat stopped by the owner.",
        place_line(state),
        "The green start button resumes from this same ring, piston and cycle.",
        "Reply with a short judgment on this stop and end with exactly [STOP]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "stop")
  end

  defp announce_reset_sure(state, source) do
    message =
      [
        "SURE? Emergency reset requested by #{source} at #{state.emergency_reset_requested_at}.",
        place_line(state),
        "This is the first of two reset outputs: the stop is still latched, nothing has restarted, and this request is recorded before any reset. Pressing the red button again confirms the reset; the reset message follows then.",
        "Reply with a short judgment on this request and end with exactly [SURE?]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "emergency_reset_request", source)
  end

  defp announce_emergency_reset(state, source) do
    message =
      [
        "EMERGENCY RESET confirmed by #{source}: the latch is cleared.",
        place_line(state),
        "This is the second of two reset outputs. The machine stays stopped: reset never restarts it, and the green start button is a separate act that resumes from this same place.",
        "Reply with a short judgment on this reset and end with exactly [RESET]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "emergency_reset", source)
  end

  defp announce_emergency_stop(state) do
    message =
      [
        "EMERGENCY STOP latched by #{state.emergency_source} at #{state.emergency_at}.",
        "Ring #{state.ring + 1}, piston #{state.piston + 1}/#{length(Microtask.catalog())}, cycle #{state.cycles}. The tunnel machine is stopped and will not advance, restart, or improve code while latched.",
        "Every open tab on the one core receives this same stop notice. Do not continue the run.",
        "Reset is deliberate and separate from start: after reset the machine stays stopped until the owner starts it again.",
        "Reply with a short judgment on this stop and end with exactly [STOP]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "emergency_stop", state.emergency_source || "owner")
  end

  defp emergency_public(state) do
    %{
      latched: Map.get(state, :emergency_latched, false),
      at: Map.get(state, :emergency_at),
      source: Map.get(state, :emergency_source),
      count: Map.get(state, :emergency_count, 0),
      reset_pending: Map.get(state, :emergency_reset_pending, false),
      reset_requested_at: Map.get(state, :emergency_reset_requested_at),
      reset_source: Map.get(state, :emergency_reset_source),
      reset:
        "two outputs: SURE? request recorded first, reset confirmed second; " <>
          "reset never restarts the machine",
      restart: "a latched stop survives application restart until reset"
    }
  end

  defp announce_pause(state) do
    message =
      [
        "Mission heartbeat paused by the owner at #{state.paused_at}.",
        "Ring #{state.ring + 1}, piston #{state.piston + 1}/#{length(Microtask.catalog())}, cycle #{state.cycles}. The tunnel machine holds its place: no piston advances and no code improves while paused, and nothing is latched.",
        "The green continue button resumes from this same ring, piston and cycle; the red stop button still latches it stopped.",
        "Reply with a short judgment on this pause and end with exactly [PAUSE]."
      ]
      |> Enum.join("\n")

    put_message(state, message, "pause")
  end

  defp announce_start(state, resumed \\ false) do
    arm = Enum.at(Microtask.catalog(), state.piston)

    message =
      [
        if(resumed,
          do:
            "Mission heartbeat resumed: the tunnel machine continues from the paused ring, piston and cycle, armed and sending.",
          else: "Mission heartbeat started: the tunnel machine is armed and sending."
        ),
        "Ring #{state.ring + 1}, piston #{state.piston + 1}/#{length(Microtask.catalog())}, cycle #{state.cycles}.",
        "Next arm: #{arm.action} (#{arm.phase}, organ #{arm.organ}, budget #{arm.budget_ms} ms).",
        path_line(path_at(state.cycles + 1)),
        station_line(path_at(state.cycles + 1)),
        hypothesis_line(path_at(state.cycles + 1)),
        "Known: #{arm.known}.",
        "To discover: #{arm.to_discover}.",
        allowed_line(state),
        "Reply with a short judgment on this report and end with exactly [CONTINUE]."
      ]
      |> Enum.join("\n")

    state
    |> supersede()
    |> Map.merge(%{
      message: message,
      message_seq: state.message_seq + 1,
      message_generated_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      message_generated_mono: System.monotonic_time(:millisecond)
    })
  end

  defp announce_piston(state, report) do
    message =
      [
        "Mission heartbeat piston report: ring #{report.ring + 1}, piston #{report.piston + 1}/#{length(Microtask.catalog())}, cycle #{report.cycle}.",
        "Arm: #{report.action} (#{report.phase}, organ #{report.organ}) #{if report.ok, do: "ok", else: "failed"} in #{report.ms} ms.",
        "Detail: #{report.detail}",
        path_line(report.path),
        station_line(report.path),
        hypothesis_line(report.path),
        improvement_line(state, report),
        "Known: #{report.known}.",
        "To discover: #{report.to_discover}.",
        allowed_line(state),
        "Predict: next arm #{report.predict.next_action} (#{report.predict.next_phase}, budget #{report.predict.budget_ms} ms).",
        "Reply with a short judgment on this report and end with exactly [CONTINUE]."
      ]
      |> Enum.join("\n")

    state
    |> supersede()
    |> Map.merge(%{
      message: message,
      message_seq: state.message_seq + 1,
      message_generated_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      message_generated_mono: System.monotonic_time(:millisecond)
    })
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
           path_line(path_at(max(state.cycles, 1))),
           station_line(path_at(max(state.cycles, 1))),
           hypothesis_line(path_at(max(state.cycles, 1))),
           "Known: #{next.known}.",
           "To discover: #{next.to_discover}.",
           allowed_line(state),
           "Predict: next ring starts with #{next.action} (#{next.phase}, budget #{next.budget_ms} ms).",
           "Reply with a short judgment on this report and end with exactly [CONTINUE]."
         ])
      |> Enum.join("\n")

    state
    |> supersede()
    |> Map.merge(%{
      message: message,
      message_seq: state.message_seq + 1,
      message_generated_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      message_generated_mono: System.monotonic_time(:millisecond)
    })
  end

  def path_at(cycle) when is_integer(cycle) and cycle > 0 do
    path = div(cycle - 1, @passes_per_path) + 1
    pass = rem(cycle - 1, @passes_per_path) + 1
    station = rem(path - 1, @specialization_stations) + 1

    %{
      path: path,
      pass: pass,
      passes_per_path: @passes_per_path,
      cycle: cycle,
      heading_degrees: rem((path - 1) * @curve_turn_degrees, 360),
      turn_degrees: if(path == 1, do: 0, else: @curve_turn_degrees),
      turned: pass == 1 and path > 1,
      next_turn_cycle: path * @passes_per_path + 1,
      specialization_station: station,
      specialization_stations: @specialization_stations,
      specialization_lap: div(path - 1, @specialization_stations) + 1,
      hypothesis_organ:
        Enum.at(Microtask.catalog(), rem(path - 1, length(Microtask.catalog()))).organ,
      basis:
        "deterministic from cycle alone: ten passes per path, heading turns " <>
          "#{@curve_turn_degrees} degrees at each path boundary, specialization " <>
          "station advances one of #{@specialization_stations} per path"
    }
  end

  defp path_line(path) do
    turn =
      if path.turned do
        "Curve turn: the previous path completed #{path.passes_per_path} passes, " <>
          "so the heading turned #{path.turn_degrees} degrees and this message " <>
          "changed path deterministically. "
      else
        ""
      end

    turn <>
      "Path #{path.path}, pass #{path.pass}/#{path.passes_per_path}, " <>
      "heading #{path.heading_degrees} degrees; next turn at cycle " <>
      "#{path.next_turn_cycle}."
  end

  defp station_line(path) do
    "Specialization station #{path.specialization_station}/" <>
      "#{path.specialization_stations}, lap #{path.specialization_lap}: judge " <>
      "this piston through that station first, from the report only; " <>
      "name what it would check in this organ and invent nothing."
  end

  defp hypothesis_line(path) do
    verdict =
      if path.pass == path.passes_per_path do
        " This is the last pass: give the path verdict, disproven or standing, " <>
          "from the ten passes of evidence."
      else
        ""
      end

    "Hypothesis for this path: the #{path.hypothesis_organ} organ is stable, " <>
      "declared and inside its budget. Collect evidence for and against it " <>
      "across the ten passes and try to disprove it, not confirm it." <> verdict
  end

  defp allowed(%{improve: true}), do: "read_only_plus_one_small_code_improvement_per_path"
  defp allowed(_state), do: "read_only"

  defp allowed_line(state) do
    if state.improve do
      "Allowed: read_only arms, plus one small code improvement at the last " <>
        "pass of each path, verified and rolled back on failure; the owner " <>
        "approves anything irreversible and every publish."
    else
      "Allowed: read_only. Arms sense and report; the owner approves anything irreversible."
    end
  end

  defp improvement_line(state, report) do
    cond do
      report.path.pass == report.path.passes_per_path and state.last_improvement ->
        "Improvement: #{state.last_improvement.detail}. " <>
          "Verify: #{state.last_improvement.verify}."

      state.improve ->
        "Improvement: one small code batch is owed at pass " <>
          "#{report.path.passes_per_path} of this path, then tested before publish."

      true ->
        "Improvement: disabled; this run only senses and reports."
    end
  end

  defp restore_notices(notices) when is_list(notices) do
    notices
    |> Enum.filter(&is_map/1)
    |> Enum.map(fn notice ->
      %{
        seq: integer(notice["seq"], 0),
        kind: notice["kind"],
        at: notice["at"],
        source: notice["source"],
        ring: integer(notice["ring"], 0),
        piston: integer(notice["piston"], 0),
        pistons_per_ring: integer(notice["pistons_per_ring"], length(Microtask.catalog())),
        cycles: integer(notice["cycles"], 0),
        path: integer(notice["path"], 0),
        pass: integer(notice["pass"], 0),
        specialization_station: integer(notice["specialization_station"], 0),
        state_path: notice["state_path"] || @state_rel,
        message: notice["message"]
      }
    end)
    |> Enum.take(-50)
  end

  defp restore_notices(_notices), do: []

  defp restore_improvement(%{} = saved) do
    %{
      changed: saved["changed"] == true,
      family: saved["family"],
      file: saved["file"],
      replacements: integer(saved["replacements"], 0),
      station: integer_or_nil(saved["station"]),
      path: integer_or_nil(saved["path"]),
      ms: integer(saved["ms"], 0),
      verify: saved["verify"],
      rollback: saved["rollback"],
      detail: saved["detail"]
    }
  end

  defp restore_improvement(_saved), do: nil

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
          acknowledged_seq: integer(get_in(saved, ["delivery", "acknowledged_seq"]), 0),
          target_ring: integer_or_nil(saved["target_ring"]),
          ring_started_at: get_in(saved, ["metrics", "current_ring", "started_at"]),
          ring_started_mono: restored_ring_mono(saved),
          ring_arm_ms: integer(get_in(saved, ["metrics", "current_ring", "arm_ms_total"]), 0),
          ring_resumed: integer(saved["piston"], 0) > 0,
          ring_history: restore_rings(get_in(saved, ["metrics", "rings"])),
          superseded_undelivered:
            integer(get_in(saved, ["metrics", "delivery", "superseded_undelivered"]), 0),
          superseded_unacknowledged:
            integer(get_in(saved, ["metrics", "delivery", "superseded_unacknowledged"]), 0),
          delivered_count:
            max(
              integer(get_in(saved, ["metrics", "delivery", "delivered"]), 0),
              integer(get_in(saved, ["delivery", "delivered_seq"]), 0)
            ),
          acknowledged_count:
            max(
              integer(get_in(saved, ["metrics", "delivery", "acknowledged"]), 0),
              integer(get_in(saved, ["delivery", "acknowledged_seq"]), 0)
            ),
          last_delivery_lag_ms:
            integer_or_nil(get_in(saved, ["metrics", "delivery", "last_delivery_lag_ms"])),
          max_delivery_lag_ms:
            integer_or_nil(get_in(saved, ["metrics", "delivery", "max_delivery_lag_ms"])),
          last_ack_lag_ms:
            integer_or_nil(get_in(saved, ["metrics", "delivery", "last_ack_lag_ms"])),
          max_ack_lag_ms:
            integer_or_nil(get_in(saved, ["metrics", "delivery", "max_ack_lag_ms"])),
          arm_stats: restore_arm_stats(get_in(saved, ["metrics", "arms"])),
          last_improvement: restore_improvement(saved["last_improvement"]),
          emergency_latched: get_in(saved, ["emergency", "latched"]) == true,
          emergency_at: get_in(saved, ["emergency", "at"]),
          emergency_source: get_in(saved, ["emergency", "source"]),
          emergency_count: integer(get_in(saved, ["emergency", "count"]), 0),
          emergency_reset_pending:
            get_in(saved, ["emergency", "latched"]) == true and
              get_in(saved, ["emergency", "reset_pending"]) == true,
          emergency_reset_requested_at: get_in(saved, ["emergency", "reset_requested_at"]),
          emergency_reset_source: get_in(saved, ["emergency", "reset_source"]),
          notices: restore_notices(saved["notices"]),
          paused: saved["paused"] == true and get_in(saved, ["emergency", "latched"]) != true,
          paused_at: if(saved["paused"] == true, do: saved["paused_at"]),
          error:
            if(get_in(saved, ["emergency", "latched"]) == true,
              do: "emergency stop latched; reset is deliberate and separate from start"
            )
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
      state:
        cond do
          state.emergency_latched -> "emergency_stopped"
          state.paused -> "paused"
          state.running -> "running"
          not is_nil(state.target_ring) and state.ring >= state.target_ring -> "completed"
          true -> "stopped"
        end,
      running: state.running,
      ring: state.ring,
      piston: state.piston,
      pistons_per_ring: length(Microtask.catalog()),
      cycles: state.cycles,
      marker: "[CONTINUE]",
      allowed: allowed(state),
      last_improvement: state.last_improvement,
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
      target_ring: state.target_ring,
      path: path_at(state.cycles + 1),
      delivery: delivery(state.message_seq, state.delivered_seq, state.acknowledged_seq),
      paused: state.paused,
      paused_at: state.paused_at,
      emergency: emergency_public(state),
      notices: state.notices,
      last_notice: List.last(state.notices),
      metrics: metrics(state),
      error: state.error
    }
  end

  defp metrics(state) do
    now_mono = System.monotonic_time(:millisecond)

    elapsed_ms =
      if state.ring_started_mono, do: max(now_mono - state.ring_started_mono, 0)

    %{
      current_ring: %{
        ring: state.ring + 1,
        pistons_done: state.piston,
        started_at: state.ring_started_at,
        elapsed_ms: elapsed_ms,
        arm_ms_total: state.ring_arm_ms,
        idle_ms: if(elapsed_ms, do: max(elapsed_ms - state.ring_arm_ms, 0)),
        errors: state.ring_errors,
        piston_interval_ms: interval_stats(state.ring_intervals),
        includes_downtime: state.ring_resumed
      },
      last_ring: List.last(state.ring_history),
      rings: state.ring_history,
      delivery: %{
        generated: state.message_seq,
        delivered: state.delivered_count,
        acknowledged: state.acknowledged_count,
        superseded_undelivered: state.superseded_undelivered,
        superseded_unacknowledged: state.superseded_unacknowledged,
        pending_age_ms:
          if(state.message_seq > state.delivered_seq and state.message_generated_mono,
            do: max(now_mono - state.message_generated_mono, 0)
          ),
        last_delivery_lag_ms: state.last_delivery_lag_ms,
        max_delivery_lag_ms: state.max_delivery_lag_ms,
        last_ack_lag_ms: state.last_ack_lag_ms,
        max_ack_lag_ms: state.max_ack_lag_ms
      },
      arms:
        Enum.map(Microtask.catalog(), fn arm ->
          stats = Map.get(state.arm_stats, arm.action, empty_arm())

          Map.merge(stats, %{
            action: arm.action,
            budget_ms: arm.budget_ms,
            avg_ms: if(stats.runs > 0, do: Float.round(stats.total_ms / stats.runs, 2))
          })
        end)
    }
  end

  defp empty_metrics do
    %{
      current_ring: %{
        ring: 1,
        pistons_done: 0,
        started_at: nil,
        elapsed_ms: nil,
        arm_ms_total: 0,
        idle_ms: nil,
        errors: 0,
        piston_interval_ms: interval_stats([]),
        includes_downtime: false
      },
      last_ring: nil,
      rings: [],
      delivery: %{
        generated: 0,
        delivered: 0,
        acknowledged: 0,
        superseded_undelivered: 0,
        superseded_unacknowledged: 0,
        pending_age_ms: nil,
        last_delivery_lag_ms: nil,
        max_delivery_lag_ms: nil,
        last_ack_lag_ms: nil,
        max_ack_lag_ms: nil
      },
      arms: []
    }
  end

  defp empty_arm,
    do: %{runs: 0, ok: 0, errors: 0, total_ms: 0, max_ms: 0, last_ms: nil, budget_breaches: 0}

  defp record_arm(stats, report) do
    current = Map.get(stats, report.action, empty_arm())

    Map.put(stats, report.action, %{
      runs: current.runs + 1,
      ok: current.ok + if(report.ok, do: 1, else: 0),
      errors: current.errors + if(report.ok, do: 0, else: 1),
      total_ms: current.total_ms + report.ms,
      max_ms: max(current.max_ms, report.ms),
      last_ms: report.ms,
      budget_breaches: current.budget_breaches + if(report.budget_breach, do: 1, else: 0)
    })
  end

  defp supersede(state) do
    cond do
      state.message_seq == 0 ->
        state

      state.message_seq > state.delivered_seq ->
        %{state | superseded_undelivered: state.superseded_undelivered + 1}

      state.message_seq > state.acknowledged_seq ->
        %{state | superseded_unacknowledged: state.superseded_unacknowledged + 1}

      true ->
        state
    end
  end

  defp lag_ms(state, seq) do
    if seq == state.message_seq and state.message_generated_mono do
      max(System.monotonic_time(:millisecond) - state.message_generated_mono, 0)
    end
  end

  defp max_lag(nil, lag), do: lag
  defp max_lag(current, nil), do: current
  defp max_lag(current, lag), do: max(current, lag)

  defp interval_stats([]), do: %{count: 0, min_ms: nil, max_ms: nil, avg_ms: nil}

  defp interval_stats(intervals) do
    %{
      count: length(intervals),
      min_ms: Enum.min(intervals),
      max_ms: Enum.max(intervals),
      avg_ms: Float.round(Enum.sum(intervals) / length(intervals), 2)
    }
  end

  defp integer_or_nil(value) when is_integer(value) and value >= 0, do: value
  defp integer_or_nil(_value), do: nil

  defp restored_ring_mono(saved) do
    with started when is_binary(started) <-
           get_in(saved, ["metrics", "current_ring", "started_at"]),
         {:ok, datetime, _offset} <- DateTime.from_iso8601(started) do
      System.monotonic_time(:millisecond) -
        max(DateTime.diff(DateTime.utc_now(), datetime, :millisecond), 0)
    else
      _ -> nil
    end
  end

  defp restore_rings(rings) when is_list(rings) do
    Enum.map(rings, fn ring ->
      %{
        ring: integer(ring["ring"], 0),
        started_at: ring["started_at"],
        completed_at: ring["completed_at"],
        wall_ms: integer(ring["wall_ms"], 0),
        arm_ms_total: integer(ring["arm_ms_total"], 0),
        idle_ms: integer(ring["idle_ms"], 0),
        pistons: integer(ring["pistons"], 0),
        errors: integer(ring["errors"], 0),
        piston_interval_ms: restore_interval(ring["piston_interval_ms"]),
        includes_downtime: ring["includes_downtime"] == true
      }
    end)
  end

  defp restore_rings(_rings), do: []

  defp restore_interval(%{} = stats) do
    %{
      count: integer(stats["count"], 0),
      min_ms: integer_or_nil(stats["min_ms"]),
      max_ms: integer_or_nil(stats["max_ms"]),
      avg_ms: stats["avg_ms"]
    }
  end

  defp restore_interval(_stats), do: interval_stats([])

  defp restore_arm_stats(arms) when is_list(arms) do
    Map.new(arms, fn arm ->
      {arm["action"],
       %{
         runs: integer(arm["runs"], 0),
         ok: integer(arm["ok"], 0),
         errors: integer(arm["errors"], 0),
         total_ms: integer(arm["total_ms"], 0),
         max_ms: integer(arm["max_ms"], 0),
         last_ms: integer_or_nil(arm["last_ms"]),
         budget_breaches: integer(arm["budget_breaches"], 0)
       }}
    end)
  end

  defp restore_arm_stats(_arms), do: %{}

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
