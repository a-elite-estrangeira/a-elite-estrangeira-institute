defmodule AEliteEstrangeira.MissionHeartbeat do
  @moduledoc false

  use GenServer

  require Logger

  alias AEliteEstrangeira.CodeImprovement
  alias AEliteEstrangeira.Fusion
  alias AEliteEstrangeira.FilesystemWatch
  alias AEliteEstrangeira.Microtask
  alias AEliteEstrangeira.Training

  @default_interval_ms 30_000
  @max_history 20
  @max_consecutive_errors 3
  @passes_per_path 10
  @specialization_stations 43
  @curve_turn_degrees 137
  @state_rel "hooks/state/mission-heartbeat.json"
  @root_files ~w(AGENTS.md SOUL.md IDENTITY.md USER.md MEMORY.md TOOLS.md HEARTBEAT.md)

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

  def reset_cycles(source \\ "owner", server \\ __MODULE__) when is_binary(source) do
    GenServer.call(server, {:reset_cycles, source})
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

  def announce_swap(file, hash_before, hash_after, server \\ __MODULE__)
      when is_binary(file) and is_binary(hash_before) and is_binary(hash_after) do
    GenServer.call(server, {:announce_swap, file, hash_before, hash_after})
  catch
    :exit, _ -> absent()
  end

  def self_stop(source \\ "owner", server \\ __MODULE__) when is_binary(source) do
    GenServer.call(server, {:self_stop, source}, 30_000)
  catch
    :exit, _ -> absent()
  end

  def swap_event(from_event, to_event, server \\ __MODULE__)
      when is_binary(from_event) and is_binary(to_event) do
    GenServer.call(server, {:swap_event, from_event, to_event})
  catch
    :exit, _ -> absent()
  end

  def play_game(name, server \\ __MODULE__) when is_binary(name) do
    GenServer.call(server, {:play_game, name, "owner"})
  catch
    :exit, _ -> absent()
  end

  def next_game(source \\ "owner", server \\ __MODULE__) when is_binary(source) do
    GenServer.call(server, {:next_game, source})
  catch
    :exit, _ -> absent()
  end

  def remove_battery(name, server \\ __MODULE__) when is_binary(name) do
    GenServer.call(server, {:remove_battery, name})
  catch
    :exit, _ -> absent()
  end

  def restore_battery(name, server \\ __MODULE__) when is_binary(name) do
    GenServer.call(server, {:restore_battery, name})
  catch
    :exit, _ -> absent()
  end

  def create_game(name, objective \\ nil, server \\ __MODULE__)
      when is_binary(name) and (is_binary(objective) or is_nil(objective)) do
    GenServer.call(server, {:create_game, name, objective})
  catch
    :exit, _ -> absent()
  end

  def fuse_batteries(first, second, powerup_level \\ 0, server \\ __MODULE__)

  def fuse_batteries(first, second, server, __MODULE__) when is_atom(server) do
    fuse_batteries(first, second, 0, server)
  end

  def fuse_batteries(first, second, powerup_level, server)
      when is_binary(first) and is_binary(second) and is_integer(powerup_level) do
    GenServer.call(server, {:fuse_batteries, first, second, powerup_level})
  catch
    :exit, _ -> absent()
  end

  def fusion_speedup(name, server \\ __MODULE__) when is_binary(name) do
    GenServer.call(server, {:fusion_speedup, name})
  catch
    :exit, _ -> absent()
  end

  def collect_fusion(name, server \\ __MODULE__) when is_binary(name) do
    GenServer.call(server, {:collect_fusion, name})
  catch
    :exit, _ -> absent()
  end

  def set_auto_rotate(enabled, server \\ __MODULE__) when is_boolean(enabled) do
    GenServer.call(server, {:set_auto_rotate, enabled})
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
      control: control(%{}),
      batteries: [],
      parts: [],
      current_event: nil,
      current_game: nil,
      auto_rotate: false,
      removed_batteries: [],
      fusion_chamber: fusion_chamber(%{}),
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
      root:
        (Keyword.get(opts, :root) || FilesystemWatch.find_root())
        |> then(fn
          root when is_binary(root) -> String.replace(root, "\\", "/")
          root -> root
        end),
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
      last_training: nil,
      geometry_shadow: nil,
      emergency_latched: false,
      emergency_at: nil,
      emergency_source: nil,
      emergency_count: 0,
      emergency_reset_pending: false,
      emergency_reset_requested_at: nil,
      emergency_reset_source: nil,
      notices: [],
      current_event: nil,
      current_game: nil,
      auto_rotate: false,
      fusion_chamber: nil,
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

  def handle_call({:reset_cycles, source}, _from, state) do
    state =
      state
      |> cancel()
      |> Map.merge(%{
        running: false,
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
        target_ring: nil,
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
        last_improvement: nil,
        last_training: nil,
        emergency_latched: false,
        emergency_at: nil,
        emergency_source: nil,
        emergency_count: 0,
        emergency_reset_pending: false,
        emergency_reset_requested_at: nil,
        emergency_reset_source: nil,
        notices: [],
        current_event: nil,
        current_game: nil,
        auto_rotate: false,
        fusion_chamber: nil,
        paused: false,
        paused_at: nil,
        error: nil
      })
      |> tap(fn reset_state -> reset_training_xp(reset_state.root) end)
      |> put_message(
        "Cycles reset to zero by #{source}: ring 1, piston 1/#{length(Microtask.catalog())}, cycle 0, path 1 pass 1/10, specialization station 1/43.\nReply with a short judgment and end with exactly [CONTINUE].",
        "cycles_reset",
        source
      )

    persist(state)
    broadcast(state, :cycles_reset)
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

  def handle_call({:announce_swap, file, hash_before, hash_after}, _from, state) do
    state =
      if file in @root_files and hash_before =~ ~r/^[0-9a-f]{12,64}$/ and
           hash_after =~ ~r/^[0-9a-f]{12,64}$/ and hash_before != hash_after do
        heading = path_at(state.cycles + 1).heading_degrees

        message =
          [
            "File swap proved in the supervision chat: #{file} updated one file at a time.",
            "Hash before: #{hash_before}. Hash after: #{hash_after}.",
            place_line(state),
            "Curve options for the next path: A keep heading #{heading} degrees, " <>
              "B turn #{@curve_turn_degrees} degrees to #{rem(heading + @curve_turn_degrees, 360)} degrees, " <>
              "C close the curve, turn #{2 * @curve_turn_degrees} degrees to #{rem(heading + 2 * @curve_turn_degrees, 360)} degrees.",
            "The next file moves only after this message is answered, so the chat itself proves each swap in order.",
            "Reply with a short judgment naming #{file}, choose one curve letter A, B or C, and end with exactly [CONTINUE]."
          ]
          |> Enum.join("\n")

        state = put_message(state, message, "file_swap")
        persist(state)
        broadcast(state, :file_swap)
        state
      else
        state
      end

    {:reply, public(state), state}
  end

  def handle_call({:swap_event, from_event, to_event}, _from, state) do
    valid = ~r/^[a-z0-9][a-z0-9_-]{0,63}$/

    state =
      if from_event =~ valid and to_event =~ valid and from_event != to_event and
           not state.emergency_latched do
        message =
          [
            "Event swap: #{from_event} -> #{to_event}, one event at a time.",
            place_line(state),
            "The machine holds its ring, piston and cycle; only the event in the seat changes, like a part swapped in the tunnel machine while the ring stands.",
            "Reply with a short judgment naming #{to_event} and end with exactly [CONTINUE]."
          ]
          |> Enum.join("\n")

        state = put_message(%{state | current_event: to_event}, message, "event_swap")
        persist(state)
        broadcast(state, :event_swap)
        state
      else
        state
      end

    {:reply, public(state), state}
  end

  def handle_call({:self_stop, source}, _from, state) do
    state =
      if not state.running and not state.paused and not state.emergency_latched do
        message =
          [
            "SELF-STOP CONFIRMED: already idle, nothing to stop.",
            place_line(state),
            "Green start is live, yellow pause and red stop are idle. Everything normal.",
            "Reply with a short judgment on this idle state and end with exactly [IDLE]."
          ]
          |> Enum.join("\n")

        state = put_message(state, message, "self_stop_confirmed", source)
        persist(state)
        broadcast(state, :self_stop_confirmed)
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
            error: "emergency stop latched by #{source}; self-stop procedure confirming"
          })
          |> cancel()
          |> announce_emergency_stop()

        persist(state)
        broadcast(state, :emergency_stop)
        true = state.emergency_latched and not state.running

        state =
          state
          |> Map.merge(%{
            emergency_reset_pending: true,
            emergency_reset_requested_at: DateTime.utc_now() |> DateTime.to_iso8601(),
            emergency_reset_source: source
          })
          |> announce_reset_sure(source)

        persist(state)
        broadcast(state, :emergency_reset_request)
        true = state.emergency_latched and state.emergency_reset_pending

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
        true = not state.emergency_latched and not state.running and not state.paused

        message =
          [
            "SELF-STOP CONFIRMED: pre-stop, latched stop, SURE? and reset each confirmed in order; the machine is idle.",
            place_line(state),
            "Green start is live, yellow pause and red stop are idle. Everything normal; green resumes from this same place.",
            "Reply with a short judgment on this idle state and end with exactly [IDLE]."
          ]
          |> Enum.join("\n")

        state = put_message(state, message, "self_stop_confirmed", source)
        persist(state)
        broadcast(state, :self_stop_confirmed)
        state
      end

    {:reply, public(state), state}
  end

  def handle_call({:play_game, name, source}, _from, state) do
    state = seat_game(state, name, source, "game_played")
    {:reply, public(state), state}
  end

  def handle_call({:next_game, source}, _from, state) do
    state = rotate_game(state, source)
    {:reply, public(state), state}
  end

  def handle_call({:set_auto_rotate, enabled}, _from, state) do
    message =
      [
        "Auto-rotate #{if enabled, do: "on", else: "off"}: at the last pass of each path the cartridge swaps itself to the next ready game.",
        place_line(state),
        "Green continues, yellow pauses, red latches stop; the swap never overrides a latched stop.",
        "Reply with a short judgment and end with exactly [CONTINUE]."
      ]
      |> Enum.join("\n")

    state = put_message(%{state | auto_rotate: enabled}, message, "auto_rotate")
    persist(state)
    broadcast(state, :auto_rotate)
    {:reply, public(state), state}
  end

  def handle_call({:remove_battery, name}, _from, state) do
    state =
      with true <- name != "mission-heartbeat",
           %{} = cartridge <- find_cartridge(state, name),
           :ok <- File.rename(cartridge.path, cartridge.path <> ".removed") do
        seated =
          if state.current_game == name do
            next_ready_name(%{state | current_game: nil})
          else
            state.current_game
          end

        message =
          [
            "Battery removed: #{name} left the panel; its file is kept as #{name}.json.removed and restore brings it back.",
            "Seated now: #{seated || "none"}.",
            place_line(state),
            "Reply with a short judgment naming #{name} and end with exactly [CONTINUE]."
          ]
          |> Enum.join("\n")

        state =
          put_message(
            %{state | current_game: seated, current_event: seated || state.current_event},
            message,
            "battery_removed"
          )

        persist(state)
        broadcast(state, :battery_removed)
        state
      else
        _ -> state
      end

    {:reply, public(state), state}
  end

  def handle_call({:restore_battery, name}, _from, state) do
    state =
      case removed_path(state, name) do
        nil ->
          state

        path ->
          case File.rename(path, String.replace_suffix(path, ".removed", "")) do
            :ok ->
              message =
                [
                  "Battery restored: #{name} is back in the panel, charge measured from its file.",
                  place_line(state),
                  "Reply with a short judgment naming #{name} and end with exactly [CONTINUE]."
                ]
                |> Enum.join("\n")

              state = put_message(state, message, "battery_restored")
              persist(state)
              broadcast(state, :battery_restored)
              state

            _ ->
              state
          end
      end

    {:reply, public(state), state}
  end

  def handle_call({:create_game, name, objective}, _from, state) do
    state =
      if valid_slug?(name) and is_binary(state.root) and find_cartridge(state, name) == nil and
           removed_path(state, name) == nil do
        definition = %{
          "name" => name,
          "family" => "game",
          "objective" =>
            objective ||
              "Knowledge test #{name}: one question per path from the seated station, answer from the report only, invent nothing, verdict at the last pass",
          "known" =>
            "Allowed read-only arms plus the answer in the supervision chat; green continues, yellow pauses, red latches stop",
          "toDiscover" =>
            "Whether the answer used only the report, named what it would check, and gave the verdict at the last pass",
          "marker" => "[CONTINUE]",
          "maxCycles" => 10,
          "surface" => Enum.map(Microtask.actions(), &%{"action" => &1})
        }

        case write_definition(state, "game", name, definition) do
          :ok -> seat_game(state, name, "owner", "game_created")
          _ -> state
        end
      else
        state
      end

    {:reply, public(state), state}
  end

  def handle_call({:fuse_batteries, first, second, powerup_level}, _from, state) do
    powerup = Fusion.powerup(powerup_level)
    increment = if powerup, do: powerup.order_increment, else: 0
    cost = if powerup, do: powerup.cost, else: 0

    state =
      with true <- first != second,
           true <- powerup_level == 0 or not is_nil(powerup),
           nil <- active_fusion(state),
           %{} = a <- find_cartridge(state, first),
           %{} = b <- find_cartridge(state, second),
           true <- a.charge == 100 and b.charge == 100,
           false <- a.excluded_from_fusion or b.excluded_from_fusion do
        target_order = min(240, a.breeding_order + b.breeding_order + increment)
        training_seconds = Fusion.training_seconds(target_order)
        started_at = DateTime.utc_now() |> DateTime.truncate(:second)
        ready_at = DateTime.add(started_at, training_seconds, :second)
        name = fusion_name(state, first, second)
        steps = Enum.uniq(a.steps ++ b.steps)

        definition = %{
          "name" => name,
          "family" => "game",
          "objective" =>
            "Fusion objective: #{first} and #{second} combined in one chamber, target order #{target_order}, tier #{tier(target_order)}, training #{training_seconds} seconds declared",
          "known" =>
            "Allowed exactly two ready objective cartridges in one chamber of capacity two; excluded cartridges never fuse; green continues, yellow pauses, red latches stop",
          "toDiscover" =>
            "Whether the fused objective keeps both parents' steps, reaches its target order, and is collected only when training is ready or sped up by the owner",
          "marker" => "[CONTINUE]",
          "maxCycles" => min(30, a.max_cycles + b.max_cycles),
          "surface" => Enum.map(steps, &%{"action" => &1}),
          "fusion" => %{
            "parents" => [first, second],
            "parent_orders" => [a.breeding_order, b.breeding_order],
            "power" => target_order,
            "target_order" => target_order,
            "tier" => tier(target_order),
            "training_seconds" => training_seconds,
            "powerup_level" => powerup_level,
            "powerup_cost" => cost,
            "order_increment" => increment,
            "started_at" => DateTime.to_iso8601(started_at),
            "ready_at" => DateTime.to_iso8601(ready_at),
            "state" => "training"
          }
        }

        case write_definition(state, "game", name, definition) do
          :ok ->
            chamber = %{
              name: name,
              parents: [first, second],
              capacity: Fusion.capacity(),
              occupied: Fusion.capacity(),
              target_order: target_order,
              tier: tier(target_order),
              training_seconds: training_seconds,
              powerup_level: powerup_level,
              powerup_cost: cost,
              order_increment: increment,
              started_at: DateTime.to_iso8601(started_at),
              ready_at: DateTime.to_iso8601(ready_at),
              speedup_cost: nil
            }

            message =
              [
                "Fusion training started: #{first} (order #{a.breeding_order}) and #{second} (order #{b.breeding_order}) occupy the chamber 2/2, target order #{target_order}, tier #{tier(target_order)}, powerup level #{powerup_level} cost #{cost} increment #{increment}, training #{training_seconds} seconds, ready at #{DateTime.to_iso8601(ready_at)}.",
                "Objective: #{definition["objective"]}",
                place_line(state),
                "Collect only when ready; owner speedup declares its cost from remaining time. Green continues, yellow pauses, red latches stop.",
                "Reply with a short judgment naming #{name} and end with exactly [CONTINUE]."
              ]
              |> Enum.join("\n")

            state =
              put_message(%{state | fusion_chamber: chamber}, message, "fusion_training", "owner")

            persist(state)
            broadcast(state, :fusion_training)
            state

          _ ->
            state
        end
      else
        _ -> state
      end

    {:reply, public(state), state}
  end

  def handle_call({:fusion_speedup, name}, _from, state) do
    state =
      case active_fusion(state) do
        %{name: ^name} = chamber ->
          remaining = max(0, DateTime.diff(parse_time(chamber.ready_at), DateTime.utc_now()))
          cost = Fusion.speedup_cost(remaining)
          ready_at = DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
          chamber = %{chamber | ready_at: ready_at, speedup_cost: cost}
          update_fusion_definition(state, name, %{"ready_at" => ready_at, "speedup_cost" => cost})

          message =
            "Fusion speedup: #{name} training finished by owner act, remaining #{remaining} seconds, declared cost #{cost}. Collect it to seat the fused objective.\n#{place_line(state)}\nReply with a short judgment naming #{name} and end with exactly [CONTINUE]."

          state =
            put_message(%{state | fusion_chamber: chamber}, message, "fusion_speedup", "owner")

          persist(state)
          broadcast(state, :fusion_speedup)
          state

        _ ->
          state
      end

    {:reply, public(state), state}
  end

  def handle_call({:collect_fusion, name}, _from, state) do
    state =
      case active_fusion(state) do
        %{name: ^name} = chamber ->
          if DateTime.compare(DateTime.utc_now(), parse_time(chamber.ready_at)) == :lt do
            state
          else
            update_fusion_definition(state, name, %{"state" => "collected"})
            state = %{state | fusion_chamber: nil}
            seat_game(state, name, "owner", "game_fused")
          end

        _ ->
          case find_cartridge(state, name) do
            %{fusion_state: "ready"} -> seat_game(state, name, "owner", "game_fused")
            _ -> state
          end
      end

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

    state = state |> award_training(report) |> geometry_shadow(report)

    state = if halted or target_reached, do: cancel(state), else: state

    if announce do
      state = announce_piston(state, report)

      state =
        if state.auto_rotate and report.path.pass == report.path.passes_per_path and
             not state.emergency_latched and not state.paused do
          rotate_game(state, "auto")
        else
          state
        end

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

  defp award_training(state, report) do
    name = state.current_game

    if is_binary(name) and is_binary(state.root) and report.ok and
         not report.budget_breach do
      path =
        state.root
        |> Path.join("hooks/definitions/**/" <> name <> ".json")
        |> Path.wildcard()
        |> List.first()

      with path when is_binary(path) <- path,
           {:ok, body} <- File.read(path),
           {:ok, %{} = definition} <- Jason.decode(body) do
        rubric = Map.get(definition, "rubric", [])
        metrics = Map.put(metrics(state), :measured_at, DateTime.to_iso8601(DateTime.utc_now()))

        awarded =
          if rubric == [] do
            {:error, "rubric required before xp"}
          else
            case Training.award(definition, length(rubric), length(rubric), metrics) do
              {:ok, updated, gained} when gained > 0 -> {:ok, updated, gained}
              _ -> Training.award(definition, length(rubric), length(rubric))
            end
          end

        case awarded do
          {:ok, updated, gained} when gained > 0 ->
            File.write(path, Jason.encode!(updated, pretty: true) <> "\n")
            training = updated["training"] || %{}
            xp = training["xp"] || 0

            next_threshold =
              Enum.find_value(training["xpLevels"] || [], fn
                [threshold | _] when is_number(threshold) and xp < threshold -> threshold
                _ -> nil
              end)

            %{
              state
              | last_training: %{
                  name: name,
                  gained: gained,
                  xp: xp,
                  level: updated["level"] || 1,
                  next_threshold: next_threshold,
                  cycle: report.cycle,
                  basis: "piston ok inside budget, rubric declared before the cycle"
                }
            }

          _ ->
            state
        end
      else
        _ -> state
      end
    else
      state
    end
  end

  defp reset_training_xp(root) when is_binary(root) do
    root
    |> Path.join("hooks/definitions/**/*.json")
    |> Path.wildcard()
    |> Enum.each(fn path ->
      with {:ok, body} <- File.read(path),
           {:ok, %{} = definition} <- Jason.decode(body),
           %{} = training <- definition["training"],
           true <- (training["xp"] || 0) != 0 or (definition["level"] || 1) != 1 do
        updated =
          definition
          |> Map.put("level", 1)
          |> Map.put("training", Map.put(training, "xp", 0))

        File.write(path, Jason.encode!(updated, pretty: true) <> "\n")
      else
        _ -> :ok
      end
    end)
  end

  defp reset_training_xp(_root), do: :ok

  defp geometry_shadow(state, report) do
    if is_binary(state.root) do
      metrics = Map.put(metrics(state), :measured_at, DateTime.to_iso8601(DateTime.utc_now()))
      problem_class = geometry_class(report.action)

      definitions =
        state.root
        |> Path.join("hooks/definitions/**/*.json")
        |> Path.wildcard()
        |> Enum.sort()
        |> Enum.flat_map(fn path ->
          with {:ok, body} <- File.read(path),
               {:ok, %{} = definition} <- Jason.decode(body) do
            [Training.enrich(definition, metrics)]
          else
            _ -> []
          end
        end)

      shadow =
        definitions
        |> Training.shadow_select(problem_class, state.current_game)
        |> Map.put("cycle", report.cycle)

      %{state | geometry_shadow: shadow}
    else
      state
    end
  rescue
    _ -> state
  end

  defp geometry_class(action) do
    %{
      "sense_skeleton" => "skeleton",
      "collect_filesystem" => "filesystem",
      "collect_database" => "database",
      "process_pressure" => "pressure",
      "analyze_security" => "security",
      "disseminate_tabs" => "tabs"
    }[action] || action
  end

  defp geometry_line(state) do
    case Map.get(state, :geometry_shadow) do
      %{
        "chosen" => chosen,
        "current" => current,
        "diverged" => diverged,
        "problemClass" => class,
        "refused" => refused
      } ->
        "Geometry shadow: class #{class}, chosen #{chosen || "none"}, current #{current || "none"}, " <>
          "diverged #{diverged}, refused #{length(refused)}; shadow records only, it does not act."

      _ ->
        "Geometry shadow: awaiting measured geometry; shadow records only, it does not act."
    end
  end

  defp training_line(state) do
    case Map.get(state, :last_training) do
      %{name: name, gained: gained, xp: xp, level: level, next_threshold: next} ->
        target = if next, do: "next level at #{next} xp", else: "top declared level reached"

        "Training: #{name} +#{gained} xp this cycle, xp #{xp}, level #{level}, #{target}."

      _ ->
        "Training: no xp this cycle; xp is earned only by a piston ok inside budget with a rubric declared before the cycle."
    end
  end

  defp announce_piston(state, report) do
    message =
      [
        "Mission heartbeat piston report: ring #{report.ring + 1}, piston #{report.piston + 1}/#{length(Microtask.catalog())}, cycle #{report.cycle}.",
        "Arm: #{report.action} (#{report.phase}, organ #{report.organ}) #{if report.ok, do: "ok", else: "failed"} in #{report.ms} ms.",
        "Detail: #{report.detail}",
        path_line(report.path),
        station_line(report.path),
        knowledge_line(report),
        hypothesis_line(report.path),
        training_line(state),
        geometry_line(state),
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

  defp knowledge_line(report) do
    case AEliteEstrangeira.KnowledgeStation.detail(
           report.path.specialization_station,
           report.phase
         ) do
      nil -> "Knowledge: database station unavailable this piston; declared, not invented."
      detail -> "Knowledge: " <> detail <> "."
    end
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
          current_game: if(is_binary(saved["current_game"]), do: saved["current_game"]),
          current_event: if(is_binary(saved["current_event"]), do: saved["current_event"]),
          auto_rotate: saved["auto_rotate"] == true,
          fusion_chamber: restore_fusion_chamber(saved["fusion_chamber"]),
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
      last_training: Map.get(state, :last_training),
      geometry_shadow: Map.get(state, :geometry_shadow),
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
      control: control(state),
      batteries: batteries(state),
      parts: parts(state),
      current_event: state.current_event,
      current_game: state.current_game,
      auto_rotate: state.auto_rotate,
      removed_batteries: removed_batteries(state),
      fusion_chamber: fusion_chamber(state),
      notices: state.notices,
      last_notice: List.last(state.notices),
      metrics: metrics(state),
      error: state.error
    }
  end

  defp control(state) do
    latched = Map.get(state, :emergency_latched, false)
    sure = latched and Map.get(state, :emergency_reset_pending, false)
    paused = Map.get(state, :paused, false) and not latched
    running = Map.get(state, :running, false) and not latched and not paused

    name =
      cond do
        sure -> "sure"
        latched -> "latched"
        paused -> "paused"
        running -> "running"
        true -> "idle"
      end

    %{
      state: name,
      green: %{
        label: if(paused, do: "CONTINUE", else: "START"),
        enabled: not running and not latched
      },
      yellow: %{label: "PAUSE", enabled: running},
      red: %{
        label: if(sure, do: "SURE?", else: "STOP"),
        enabled: running or paused or latched
      },
      hint:
        "one press per state: green starts or continues, yellow pauses the run, red latches stop; after stop and reset the machine is idle"
    }
  end

  defp batteries(state), do: Enum.map(cartridges(state), &Map.delete(&1, :path))

  defp cartridges(state) do
    root = Map.get(state, :root)
    metrics = Map.put(metrics(state), :measured_at, DateTime.to_iso8601(DateTime.utc_now()))

    if is_binary(root) do
      root
      |> Path.join("hooks/definitions/**/*.json")
      |> Path.wildcard()
      |> Enum.sort()
      |> Enum.map(&cartridge(state, root, &1, metrics))
      |> Enum.uniq_by(& &1.name)
      |> Enum.with_index(1)
      |> Enum.map(fn {cartridge, index} -> Map.put(cartridge, :load_order, index) end)
    else
      []
    end
  end

  defp cartridge(state, root, path, metrics) do
    rel = Path.relative_to(path, Path.join(root, "hooks/definitions"))
    family = Path.dirname(rel)
    name = Path.basename(rel, ".json")

    definition =
      case File.read(path) do
        {:ok, body} ->
          case Jason.decode(body) do
            {:ok, %{} = decoded} -> decoded
            _ -> nil
          end

        _ ->
          nil
      end

    fusion = definition && definition["fusion"]
    fusion_state = fusion_state(fusion)
    training_charge = fusion_charge(fusion)

    charge =
      cond do
        definition == nil -> 0
        fusion_state == "training" -> training_charge
        true -> 100
      end

    steps =
      case definition && definition["surface"] do
        list when is_list(list) ->
          Enum.flat_map(list, fn
            %{"action" => action} when is_binary(action) -> [action]
            _ -> []
          end)

        _ ->
          []
      end

    max_cycles =
      case definition && definition["maxCycles"] do
        value when is_integer(value) and value > 0 -> value
        _ -> 10
      end

    text_life =
      [
        definition && definition["objective"],
        definition && definition["known"],
        definition && definition["toDiscover"]
      ]
      |> Enum.filter(&is_binary/1)
      |> Enum.map(&String.length/1)
      |> Enum.sum()

    stats = %{
      attack: length(steps),
      attack_range: steps |> Enum.uniq() |> length(),
      attack_interval: max_cycles,
      defense: if(is_binary(definition && definition["known"]), do: 1, else: 0),
      life: max(20, text_life + length(steps) * 120 + max_cycles * 40),
      velocity: max_cycles
    }

    breeding_order =
      case fusion do
        %{"target_order" => value} when is_integer(value) -> min(240, max(1, value))
        %{"power" => value} when is_integer(value) -> min(240, max(1, value))
        _ -> Fusion.order_from_life(stats.life)
      end

    power = breeding_order
    active = Map.get(state, :current_game) == name
    latched = Map.get(state, :emergency_latched, false)
    paused = Map.get(state, :paused, false)
    running = Map.get(state, :running, false)

    motion =
      cond do
        definition == nil -> "fault"
        fusion_state == "training" -> "charging"
        latched -> "latched"
        paused and active -> "held"
        running and active -> "playing"
        running -> "charging"
        active -> "breathing"
        true -> "ready"
      end

    excluded_reason =
      cond do
        definition == nil -> "fault"
        name == "mission-heartbeat" -> "engine"
        String.contains?(String.downcase(name), "chained") -> "chained"
        family == "worker" -> "worker"
        get_in(definition, ["fusion", "excluded"]) == true -> "listed"
        fusion_state == "training" -> "training"
        true -> nil
      end

    %{
      name: name,
      family: family,
      kind: if(family == "game", do: "game", else: "cartridge"),
      charge: charge,
      state:
        cond do
          definition == nil -> "fault"
          fusion_state == "training" -> "training"
          true -> "ready"
        end,
      active: active,
      animated: true,
      motion: motion,
      period_ms: if(active, do: 600, else: 1600),
      steps: steps,
      step_count: length(steps),
      max_cycles: max_cycles,
      power: power,
      tier: tier(power),
      training_seconds: Fusion.training_seconds(power),
      training:
        if(definition,
          do: definition |> Training.enrich(metrics) |> Map.get("training")
        ),
      breeding_order: breeding_order,
      stats: stats,
      fusion_state: fusion_state,
      fusion: fusion,
      excluded_from_fusion: not is_nil(excluded_reason),
      excluded_reason: excluded_reason,
      objective: definition && definition["objective"],
      path: path
    }
  end

  defp tier(order), do: Fusion.tier(order)

  defp fusion_state(%{"state" => "training", "ready_at" => ready_at}) do
    if DateTime.compare(DateTime.utc_now(), parse_time(ready_at)) == :lt,
      do: "training",
      else: "ready"
  end

  defp fusion_state(%{"state" => state}) when is_binary(state), do: state
  defp fusion_state(_fusion), do: nil

  defp fusion_charge(%{"started_at" => started_at, "training_seconds" => seconds})
       when is_integer(seconds) and seconds > 0 do
    elapsed = max(0, DateTime.diff(DateTime.utc_now(), parse_time(started_at)))
    min(99, div(elapsed * 100, seconds))
  end

  defp fusion_charge(_fusion), do: 0

  defp parse_time(value) when is_binary(value) do
    case DateTime.from_iso8601(value) do
      {:ok, time, _offset} -> time
      _ -> DateTime.utc_now()
    end
  end

  defp parse_time(_value), do: DateTime.utc_now()

  defp active_fusion(state) do
    case Map.get(state, :fusion_chamber) do
      %{} = chamber ->
        if DateTime.compare(DateTime.utc_now(), parse_time(chamber.ready_at)) == :lt,
          do: chamber,
          else: chamber

      _ ->
        nil
    end
  end

  defp fusion_chamber(state) do
    chamber = Map.get(state, :fusion_chamber)

    base = %{
      capacity: Fusion.capacity(),
      occupied: if(chamber, do: Fusion.capacity(), else: 0),
      state:
        if(chamber,
          do: fusion_state(%{"state" => "training", "ready_at" => chamber.ready_at}),
          else: "empty"
        ),
      powerups: Fusion.powerups()
    }

    if chamber, do: Map.merge(base, chamber), else: Map.merge(base, %{name: nil, parents: []})
  end

  defp restore_fusion_chamber(%{"name" => name, "parents" => parents} = saved)
       when is_binary(name) and is_list(parents) do
    %{
      name: name,
      parents: parents,
      capacity: Fusion.capacity(),
      occupied: Fusion.capacity(),
      target_order: integer(saved["target_order"], 0),
      tier: integer(saved["tier"], 1),
      training_seconds: integer(saved["training_seconds"], 0),
      powerup_level: integer(saved["powerup_level"], 0),
      powerup_cost: integer(saved["powerup_cost"], 0),
      order_increment: integer(saved["order_increment"], 0),
      started_at: saved["started_at"],
      ready_at: saved["ready_at"],
      speedup_cost: integer_or_nil(saved["speedup_cost"])
    }
  end

  defp restore_fusion_chamber(_saved), do: nil

  defp update_fusion_definition(state, name, changes) do
    case find_cartridge(state, name) do
      %{path: path} ->
        with {:ok, body} <- File.read(path),
             {:ok, definition} <- Jason.decode(body) do
          fusion = Map.merge(definition["fusion"] || %{}, changes)
          File.write(path, Jason.encode!(Map.put(definition, "fusion", fusion)) <> "\n")
        else
          _ -> :error
        end

      _ ->
        :error
    end
  end

  defp valid_slug?(name), do: name =~ ~r/^[a-z0-9][a-z0-9_-]{0,63}$/

  defp find_cartridge(state, name) do
    Enum.find(cartridges(state), &(&1.name == name))
  end

  defp ready_cartridges(state) do
    Enum.filter(cartridges(state), &(&1.charge == 100))
  end

  defp next_ready_name(state) do
    ready = ready_cartridges(state)
    names = Enum.map(ready, & &1.name)

    case Enum.find_index(names, &(&1 == state.current_game)) do
      nil -> List.first(names)
      index -> Enum.at(names, rem(index + 1, length(names)))
    end
  end

  defp seat_game(state, name, source, kind) do
    case find_cartridge(state, name) do
      %{charge: 100} = cartridge when not state.emergency_latched ->
        verb =
          case kind do
            "game_created" -> "New game created and seated"
            "game_fused" -> "Fusion complete and seated"
            "game_swapped" -> "Cartridge swapped itself"
            _ -> "Game seated"
          end

        message =
          [
            "#{verb}: #{name} (#{cartridge.kind}, power #{cartridge.power}, tier #{cartridge.tier}, charge #{cartridge.charge}%, motion #{cartridge.motion}).",
            "Objective: #{cartridge.objective}",
            place_line(state),
            "Green continues, yellow pauses, red latches stop; next cartridge, remove, restore, create and fuse are one call each.",
            "Reply with a short judgment naming #{name} and end with exactly [CONTINUE]."
          ]
          |> Enum.join("\n")

        state =
          put_message(
            %{state | current_game: name, current_event: name},
            message,
            kind,
            source
          )

        persist(state)
        broadcast(state, String.to_atom(kind))
        state

      _ ->
        state
    end
  end

  defp rotate_game(state, source) do
    case next_ready_name(state) do
      nil -> state
      name -> seat_game(state, name, source, "game_swapped")
    end
  end

  defp removed_batteries(state) do
    root = Map.get(state, :root)

    if is_binary(root) do
      root
      |> Path.join("hooks/definitions/**/*.json.removed")
      |> Path.wildcard()
      |> Enum.sort()
      |> Enum.map(fn path ->
        %{name: path |> Path.basename() |> String.replace_suffix(".json.removed", "")}
      end)
    else
      []
    end
  end

  defp removed_path(state, name) do
    root = Map.get(state, :root)

    if is_binary(root) and valid_slug?(name) do
      root
      |> Path.join("hooks/definitions/**/#{name}.json.removed")
      |> Path.wildcard()
      |> List.first()
    end
  end

  defp write_definition(state, family, name, definition) do
    dir = Path.join([state.root, "hooks", "definitions", family])
    File.mkdir_p!(dir)
    path = Path.join(dir, name <> ".json")

    if File.exists?(path) do
      :error
    else
      File.write(path, Jason.encode!(definition) <> "\n")
    end
  rescue
    _ -> :error
  end

  defp fusion_name(state, first, second) do
    base =
      (first <> "-" <> second)
      |> String.slice(0, 56)
      |> String.trim_trailing("-")

    if find_cartridge(state, base) == nil and removed_path(state, base) == nil do
      base
    else
      Enum.find_value(2..99, fn n ->
        candidate = "#{String.slice(base, 0, 52)}-#{n}"
        if find_cartridge(state, candidate) == nil, do: candidate
      end)
    end
  end

  defp parts(state) do
    root = Map.get(state, :root)

    roles = %{
      "AGENTS.md" => "operation",
      "SOUL.md" => "voice",
      "IDENTITY.md" => "identity",
      "USER.md" => "owner",
      "MEMORY.md" => "memory",
      "TOOLS.md" => "tools",
      "HEARTBEAT.md" => "heartbeat"
    }

    Enum.map(@root_files, fn file ->
      hash =
        if is_binary(root) do
          case File.read(Path.join(root, file)) do
            {:ok, body} ->
              :crypto.hash(:sha256, body) |> Base.encode16(case: :lower) |> binary_part(0, 12)

            _ ->
              nil
          end
        end

      %{file: file, role: roles[file], hash: hash, state: if(hash, do: "seated", else: "missing")}
    end)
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
