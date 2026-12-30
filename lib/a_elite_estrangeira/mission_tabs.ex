defmodule AEliteEstrangeira.MissionTabs do
  @moduledoc false

  use GenServer

  @core "mission"
  @session "mission-core"
  @max_external 4
  @max_internal 1
  @max_hops 100
  @max_text_bytes 4_000
  @dance_period_ms 4_000
  @cell_aspect 1.6
  @boot_url "https://muse.ai"

  def core, do: @core
  def session, do: @session
  def max_external, do: @max_external
  def max_internal, do: @max_internal
  def boot_url, do: @boot_url

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def open_tab(id, kind, opts \\ [])
      when is_binary(id) and kind in [:external, :internal] do
    GenServer.call(server(opts), {:open_tab, id, kind, opts})
  end

  def close_tab(id, opts \\ []) when is_binary(id) do
    GenServer.call(server(opts), {:close_tab, id})
  end

  def tabs(opts \\ []), do: GenServer.call(server(opts), :tabs)

  def relay(from_id, to_id, text, opts \\ [])
      when is_binary(from_id) and is_binary(to_id) and is_binary(text) do
    GenServer.call(server(opts), {:relay, from_id, to_id, text, opts})
  end

  def ping_pong(first_id, second_id, text, rounds, opts \\ [])
      when is_binary(first_id) and is_binary(second_id) and is_binary(text) and
             is_integer(rounds) do
    GenServer.call(server(opts), {:ping_pong, first_id, second_id, text, rounds, opts})
  end

  def bind_chat(tab_id, chat_id, opts \\ [])
      when is_binary(tab_id) and is_binary(chat_id) do
    GenServer.call(server(opts), {:bind_chat, tab_id, chat_id, opts})
  end

  def team_ping_pong(text, rounds, opts \\ [])
      when is_binary(text) and is_integer(rounds) do
    GenServer.call(server(opts), {:team_ping_pong, text, rounds, opts})
  end

  def declare_chat_inventory(chats, opts \\ []) when is_list(chats) do
    GenServer.call(server(opts), {:declare_chat_inventory, chats, opts})
  end

  def chat_inventory(opts \\ []), do: GenServer.call(server(opts), :chat_inventory)

  def chair_dance_start(opts \\ []), do: GenServer.call(server(opts), {:chair_dance_start, opts})

  def chair_dance_step(opts \\ []), do: GenServer.call(server(opts), {:chair_dance_step, opts})

  def chair_dance_confirm(chats, opts \\ []) when is_list(chats) do
    GenServer.call(server(opts), {:chair_dance_confirm, chats, opts})
  end

  def chair_dance(opts \\ []), do: GenServer.call(server(opts), :chair_dance)

  def corners(opts \\ []), do: GenServer.call(server(opts), :corners)

  def hops(opts \\ []), do: GenServer.call(server(opts), :hops)

  def broadcast_emergency(text, opts \\ []) when is_binary(text) do
    GenServer.call(server(opts), {:broadcast_notice, "emergency_stop", text, opts})
  end

  def broadcast_notice(kind, text, opts \\ [])
      when is_binary(kind) and is_binary(text) do
    GenServer.call(server(opts), {:broadcast_notice, kind, text, opts})
  end

  def notices(opts \\ []), do: GenServer.call(server(opts), :notices)

  def routing(opts \\ []), do: GenServer.call(server(opts), :routing)

  def match(opts \\ []), do: GenServer.call(server(opts), :match)

  def route(mode, tab_id \\ nil, opts \\ [])
      when mode in [:follow_command, :pinned] do
    GenServer.call(server(opts), {:route, mode, tab_id, opts})
  end

  def command_seen(tab_id, source, opts \\ [])
      when is_binary(tab_id) and is_binary(source) do
    GenServer.call(server(opts), {:command_seen, tab_id, source, opts})
  end

  def emergency(opts \\ []), do: GenServer.call(server(opts), :emergency)

  def launched_on_boot?(opts \\ []), do: GenServer.call(server(opts), :launched_on_boot)

  def snapshot(opts \\ []) do
    tabs = tabs(opts)
    now_ms = Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
    width = Keyword.get(opts, :width, 1920)
    height = Keyword.get(opts, :height, 1080)

    %{
      core: @core,
      session: @session,
      max_external: @max_external,
      max_internal: @max_internal,
      external_count: Enum.count(tabs, &(&1.kind == :external)),
      internal_count: Enum.count(tabs, &(&1.kind == :internal)),
      launched_on_boot: launched_on_boot?(opts),
      tabs: tabs,
      layout: layout_cells(tabs, width, height),
      dance: dance(tabs, now_ms),
      hops: hops(opts),
      routing: routing(opts),
      corners: corners(opts),
      chat_inventory: chat_inventory(opts),
      chair_dance: chair_dance(opts),
      match: match(opts),
      emergency: emergency(opts),
      notices: notices(opts),
      last_notice: List.last(notices(opts))
    }
  end

  def layout(tabs, width, height, gap \\ 8)

  def layout(tabs, width, height, gap)
      when is_list(tabs) and is_number(width) and is_number(height) and is_number(gap) do
    if width > 0 and height > 0 and gap >= 0 do
      {:ok, layout_cells(tabs, width, height, gap)}
    else
      {:error, :invalid_viewport}
    end
  end

  def layout(_tabs, _width, _height, _gap), do: {:error, :invalid_viewport}

  def dance(tabs, now_ms, period_ms \\ @dance_period_ms)
      when is_list(tabs) and is_integer(now_ms) and is_integer(period_ms) and period_ms > 0 do
    phase = frac(now_ms / period_ms)
    count = max(length(tabs), 1)

    %{
      period_ms: period_ms,
      phase: phase,
      tabs:
        tabs
        |> Enum.with_index()
        |> Enum.map(fn {tab, index} ->
          offset = index / count
          %{id: tab_id(tab), index: index, offset: offset, phase: frac(phase + offset)}
        end)
    }
  end

  @impl true
  def init(opts) do
    launched_on_boot = Keyword.get(opts, :autostart, false) == true
    now_ms = Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
    url = Keyword.get(opts, :url, @boot_url)
    tabs = if launched_on_boot, do: boot_tabs(now_ms, url), else: %{}

    {:ok,
     %{
       tabs: tabs,
       hops: [],
       seq: 0,
       emergency: nil,
       notices: [],
       routing: %{
         mode: :follow_command,
         pinned_tab: nil,
         last_command_tab: "internal",
         last_command_source: nil,
         last_command_at_ms: nil
       },
       launched_on_boot: launched_on_boot,
       match: nil,
       chat_inventory: %{declared: false, chats: [], main_count: 0, side_count: 0, at_ms: nil},
       chair_dance: %{state: "idle", queue: [], steps: [], hold: nil}
     }}
  end

  defp boot_tabs(now_ms, url) do
    external =
      Map.new(1..@max_external, fn slot ->
        id = "external-#{slot}"
        {id, boot_tab(id, :external, slot, now_ms, url)}
      end)

    Map.put(external, "internal", boot_tab("internal", :internal, 1, now_ms, url))
  end

  defp boot_tab(id, kind, slot, now_ms, url) do
    Map.merge(
      %{
        id: id,
        kind: kind,
        slot: slot,
        core: @core,
        session: @session,
        url: url,
        bound: false,
        chat_id: nil,
        chat_title: nil,
        opened_at_ms: now_ms,
        last_seen_ms: now_ms
      },
      identity(kind, slot)
    )
  end

  defp identity(:external, 1),
    do: %{corner: "top_left", team: "top", agent: "the-corpus"}

  defp identity(:external, 2),
    do: %{corner: "top_right", team: "top", agent: "the-custodian"}

  defp identity(:external, 3),
    do: %{corner: "bottom_left", team: "bottom", agent: "jasom-lam"}

  defp identity(:external, 4),
    do: %{corner: "bottom_right", team: "bottom", agent: "mission-operator"}

  defp identity(:internal, _slot),
    do: %{corner: "center", team: "referee", agent: "mission-core"}

  defp identity(_kind, _slot), do: %{corner: nil, team: nil, agent: nil}

  @impl true
  def handle_call({:open_tab, id, kind, opts}, _from, state) do
    id = String.trim(id)
    core = Keyword.get(opts, :core, @core)
    session = Keyword.get(opts, :session, @session)
    now_ms = Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))

    cond do
      id == "" ->
        {:reply, {:error, :invalid_tab}, state}

      core != @core ->
        {:reply, {:error, :core_mismatch}, state}

      session != @session ->
        {:reply, {:error, :session_mismatch}, state}

      true ->
        case Map.get(state.tabs, id) do
          %{kind: ^kind} = tab ->
            tab =
              tab
              |> Map.merge(identity(kind, tab.slot))
              |> Map.merge(%{
                url: Keyword.get(opts, :url, tab.url),
                bound: Keyword.get(opts, :bound, Map.get(tab, :bound, false)),
                chat_id: Keyword.get(opts, :chat_id, Map.get(tab, :chat_id)),
                chat_title: Keyword.get(opts, :chat_title, Map.get(tab, :chat_title)),
                agent: Keyword.get(opts, :agent, Map.get(tab, :agent)),
                last_seen_ms: now_ms
              })

            {:reply, {:ok, tab}, put_in(state, [:tabs, id], tab)}

          %{} = tab ->
            move_tab(state, tab, kind, opts, now_ms)

          nil ->
            case free_slot(state.tabs, kind) do
              nil ->
                {:reply, {:error, :kind_full}, state}

              slot ->
                tab =
                  Map.merge(
                    %{
                      id: id,
                      kind: kind,
                      slot: slot,
                      core: @core,
                      session: @session,
                      url: Keyword.get(opts, :url),
                      bound: Keyword.get(opts, :bound, false),
                      chat_id: Keyword.get(opts, :chat_id),
                      chat_title: Keyword.get(opts, :chat_title),
                      opened_at_ms: now_ms,
                      last_seen_ms: now_ms
                    },
                    identity(kind, slot)
                  )
                  |> Map.put(:agent, Keyword.get(opts, :agent, identity(kind, slot).agent))

                {:reply, {:ok, tab}, put_in(state, [:tabs, id], tab)}
            end
        end
    end
  end

  def handle_call({:close_tab, id}, _from, state) do
    if Map.has_key?(state.tabs, id) do
      routing =
        state.routing
        |> clear_routing_tab(:pinned_tab, id)
        |> clear_routing_tab(:last_command_tab, id)

      {:reply, :ok, %{state | tabs: Map.delete(state.tabs, id), routing: routing}}
    else
      {:reply, {:error, :not_found}, state}
    end
  end

  def handle_call(:tabs, _from, state), do: {:reply, ordered_tabs(state.tabs), state}
  def handle_call(:hops, _from, state), do: {:reply, state.hops, state}
  def handle_call(:emergency, _from, state), do: {:reply, state.emergency, state}

  def handle_call(:launched_on_boot, _from, state),
    do: {:reply, state.launched_on_boot, state}

  def handle_call(:notices, _from, state), do: {:reply, state.notices, state}

  def handle_call(:routing, _from, state), do: {:reply, routing_view(state), state}

  def handle_call(:corners, _from, state), do: {:reply, corners_view(state), state}

  def handle_call(:match, _from, state), do: {:reply, state.match, state}

  def handle_call({:bind_chat, tab_id, chat_id, opts}, _from, state) do
    chat_id = String.trim(chat_id)

    cond do
      not Map.has_key?(state.tabs, tab_id) ->
        {:reply, {:error, :unknown_tab}, state}

      chat_id == "" ->
        {:reply, {:error, :invalid_chat}, state}

      true ->
        tab = %{
          state.tabs[tab_id]
          | chat_id: chat_id,
            chat_title: Keyword.get(opts, :chat_title, Map.get(state.tabs[tab_id], :chat_title)),
            url: Keyword.get(opts, :url, state.tabs[tab_id].url),
            bound: Keyword.get(opts, :bound, true),
            last_seen_ms: Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
        }

        state = %{state | tabs: Map.put(state.tabs, tab_id, tab)}
        {:reply, {:ok, %{tab: tab, corners: corners_view(state)}}, state}
    end
  end

  def handle_call(:chat_inventory, _from, state), do: {:reply, state.chat_inventory, state}

  def handle_call(:chair_dance, _from, state), do: {:reply, state.chair_dance, state}

  def handle_call({:declare_chat_inventory, chats, opts}, _from, state) do
    inventory = inventory_view(chats, opts)
    {:reply, {:ok, inventory}, %{state | chat_inventory: inventory}}
  end

  def handle_call({:chair_dance_start, _opts}, _from, state) do
    queue =
      state
      |> corners_view()
      |> Map.fetch!(:screens)
      |> Enum.filter(&is_binary(&1.chat_id))
      |> Enum.map(& &1.id)

    dance = %{
      state: if(queue == [], do: "done", else: "ready"),
      queue: queue,
      steps: [],
      hold: nil
    }

    {:reply, {:ok, dance}, %{state | chair_dance: dance}}
  end

  def handle_call({:chair_dance_step, opts}, _from, state) do
    dance = state.chair_dance

    cond do
      not is_nil(dance.hold) ->
        {:reply, {:error, :hold_pending}, state}

      dance.queue == [] ->
        {:reply, {:error, :chair_dance_done}, state}

      true ->
        [tab_id | queue] = dance.queue
        tab = Map.fetch!(state.tabs, tab_id)
        removed_chat_id = Map.get(tab, :chat_id)
        main? = main_chat?(state.chat_inventory, removed_chat_id)

        tab = %{tab | chat_id: nil, chat_title: nil, bound: false}
        state = %{state | tabs: Map.put(state.tabs, tab_id, tab)}
        corners = corners_view(state)

        step = %{
          chair: tab_id,
          corner: Map.get(tab, :corner),
          team: Map.get(tab, :team),
          agent: Map.get(tab, :agent),
          removed_chat_id: removed_chat_id,
          chat_kind: if(main?, do: "main", else: "side"),
          distinct_chats: corners.distinct_chats,
          duplicate_chat_ids: corners.duplicate_chat_ids,
          unassigned_corners: corners.unassigned_corners,
          hold: true,
          verdict:
            if(main?,
              do:
                "seat removed and held; the main chat itself is not deletable, only its duplicate seat is gone",
              else:
                "seat removed and held; confirm the chat is absent from the chat list before the next chair"
            ),
          at_ms: Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
        }

        dance = %{
          dance
          | state: "holding",
            queue: queue,
            steps: dance.steps ++ [step],
            hold: step
        }

        {:reply, {:ok, %{step: step, chair_dance: dance, corners: corners}},
         %{state | chair_dance: dance}}
    end
  end

  def handle_call({:chair_dance_confirm, chats, opts}, _from, state) do
    dance = state.chair_dance
    inventory = inventory_view(chats, opts)
    state = %{state | chat_inventory: inventory}

    cond do
      is_nil(dance.hold) ->
        {:reply, {:error, :no_hold}, state}

      dance.hold.chat_kind == "side" and
          Enum.any?(inventory.chats, &(&1.id == dance.hold.removed_chat_id)) ->
        {:reply, {:error, :chat_still_listed}, state}

      true ->
        confirmed = Map.merge(dance.hold, %{hold: false, confirmed_gone: true})

        dance = %{
          dance
          | state: if(dance.queue == [], do: "done", else: "ready"),
            steps: List.replace_at(dance.steps, -1, confirmed),
            hold: nil
        }

        {:reply, {:ok, %{confirmed: confirmed, chair_dance: dance, chat_inventory: inventory}},
         %{state | chair_dance: dance}}
    end
  end

  def handle_call({:route, :follow_command, _tab_id, _opts}, _from, state) do
    routing = %{state.routing | mode: :follow_command, pinned_tab: nil}
    state = %{state | routing: routing}
    {:reply, {:ok, routing_view(state)}, state}
  end

  def handle_call({:route, :pinned, tab_id, _opts}, _from, state) do
    if Map.has_key?(state.tabs, tab_id) do
      routing = %{state.routing | mode: :pinned, pinned_tab: tab_id}
      state = %{state | routing: routing}
      {:reply, {:ok, routing_view(state)}, state}
    else
      {:reply, {:error, :unknown_tab}, state}
    end
  end

  def handle_call({:command_seen, tab_id, source, opts}, _from, state) do
    if Map.has_key?(state.tabs, tab_id) do
      now_ms = Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
      tab = %{state.tabs[tab_id] | last_seen_ms: now_ms}

      routing = %{
        state.routing
        | last_command_tab: tab_id,
          last_command_source: source,
          last_command_at_ms: now_ms
      }

      state = %{state | tabs: Map.put(state.tabs, tab_id, tab), routing: routing}
      {:reply, {:ok, routing_view(state)}, state}
    else
      {:reply, {:error, :unknown_tab}, state}
    end
  end

  def handle_call({:broadcast_notice, kind, text, opts}, _from, state) do
    tabs = ordered_tabs(state.tabs)
    seq = state.seq + 1

    recipients =
      Enum.map(tabs, fn tab ->
        %{id: tab.id, kind: tab.kind, slot: tab.slot, delivery: "notice_recorded_for_tab"}
      end)

    notice = %{
      seq: seq,
      kind: kind,
      text: text,
      core: @core,
      session: @session,
      max_external: @max_external,
      max_internal: @max_internal,
      recipients: recipients,
      external_recipients: Enum.count(recipients, &(&1.kind == :external)),
      internal_recipients: Enum.count(recipients, &(&1.kind == :internal)),
      at_ms: Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond)),
      wall: Keyword.get(opts, :wall, DateTime.utc_now() |> DateTime.to_iso8601())
    }

    state = %{
      state
      | notices: Enum.take(state.notices ++ [notice], -50),
        seq: seq,
        emergency: if(kind == "emergency_stop", do: notice, else: state.emergency)
    }

    {:reply, {:ok, notice}, state}
  end

  def handle_call({:relay, from_id, to_id, text, opts}, _from, state) do
    case record_hop(state, from_id, to_id, text, opts) do
      {:ok, hop, state} -> {:reply, {:ok, hop}, state}
      {:error, reason} -> {:reply, {:error, reason}, state}
    end
  end

  def handle_call({:ping_pong, first_id, second_id, text, rounds, opts}, _from, state) do
    if rounds < 1 or rounds > 10 do
      {:reply, {:error, :invalid_rounds}, state}
    else
      pairs =
        Enum.flat_map(1..rounds, fn _ -> [{first_id, second_id}, {second_id, first_id}] end)

      result =
        Enum.reduce_while(pairs, {:ok, [], state}, fn {from_id, to_id}, {:ok, hops, acc} ->
          case record_hop(acc, from_id, to_id, text, opts) do
            {:ok, hop, acc} -> {:cont, {:ok, hops ++ [hop], acc}}
            {:error, reason} -> {:halt, {:error, reason}}
          end
        end)

      case result do
        {:ok, hops, state} -> {:reply, {:ok, hops}, state}
        {:error, reason} -> {:reply, {:error, reason}, state}
      end
    end
  end

  def handle_call({:team_ping_pong, text, rounds, opts}, _from, state) do
    text = String.trim(text)
    corners = corners_view(state)

    cond do
      rounds < 1 or rounds > 10 ->
        {:reply, {:error, :invalid_rounds}, state}

      text == "" ->
        {:reply, {:error, :empty_text}, state}

      byte_size(text) > @max_text_bytes ->
        {:reply, {:error, :text_too_large}, state}

      length(corners.screens) != 4 ->
        {:reply, {:error, :corners_incomplete}, state}

      true ->
        mode = if corners.distinct_chats == 4, do: "live", else: "rehearsal"
        match_id = "match-#{state.seq + 1}"

        pairs =
          Enum.flat_map(1..rounds, fn round ->
            [
              {round, "serve", "external-1", "external-3"},
              {round, "serve", "external-2", "external-4"},
              {round, "return", "external-3", "external-2"},
              {round, "return", "external-4", "external-1"}
            ]
          end)

        result =
          Enum.reduce_while(pairs, {:ok, [], state}, fn {round, phase, from_id, to_id},
                                                        {:ok, hops, acc} ->
            hop_text = "#{text} [#{match_id} round #{round} #{phase}]"

            case record_hop(acc, from_id, to_id, hop_text, opts) do
              {:ok, hop, acc} ->
                hop =
                  Map.merge(hop, %{
                    match_id: match_id,
                    mode: mode,
                    round: round,
                    phase: phase,
                    corner_from: acc.tabs[from_id].corner,
                    corner_to: acc.tabs[to_id].corner,
                    team_from: acc.tabs[from_id].team,
                    team_to: acc.tabs[to_id].team,
                    agent_from: acc.tabs[from_id].agent,
                    agent_to: acc.tabs[to_id].agent,
                    chat_from: Map.get(acc.tabs[from_id], :chat_id),
                    chat_to: Map.get(acc.tabs[to_id], :chat_id)
                  })

                acc = %{acc | hops: Enum.take(Enum.drop(acc.hops, -1) ++ [hop], -@max_hops)}
                {:cont, {:ok, hops ++ [hop], acc}}

              {:error, reason} ->
                {:halt, {:error, reason}}
            end
          end)

        case result do
          {:ok, hops, state} ->
            match = %{
              id: match_id,
              mode: mode,
              rounds: rounds,
              hops: hops,
              distinct_chats: corners.distinct_chats,
              duplicate_chat_ids: corners.duplicate_chat_ids,
              unassigned_corners: corners.unassigned_corners,
              teams: %{top: ["external-1", "external-2"], bottom: ["external-3", "external-4"]},
              verdict:
                if(mode == "live",
                  do: "four distinct chats recognized; live 2v2 recorded",
                  else: "rehearsal only; four distinct chats are not bound yet"
                )
            }

            {:reply, {:ok, match}, %{state | match: match}}

          {:error, reason} ->
            {:reply, {:error, reason}, state}
        end
    end
  end

  defp move_tab(state, tab, kind, opts, now_ms) do
    others = Map.delete(state.tabs, tab.id)

    case free_slot(others, kind) do
      nil ->
        {:reply, {:error, :kind_full}, state}

      slot ->
        tab =
          tab
          |> Map.merge(identity(kind, slot))
          |> Map.merge(%{
            kind: kind,
            slot: slot,
            url: Keyword.get(opts, :url, tab.url),
            bound: Keyword.get(opts, :bound, Map.get(tab, :bound, false)),
            chat_id: Keyword.get(opts, :chat_id, Map.get(tab, :chat_id)),
            chat_title: Keyword.get(opts, :chat_title, Map.get(tab, :chat_title)),
            agent: Keyword.get(opts, :agent, Map.get(tab, :agent)),
            last_seen_ms: now_ms
          })

        {:reply, {:ok, tab}, put_in(state, [:tabs, tab.id], tab)}
    end
  end

  defp record_hop(state, from_id, to_id, text, opts) do
    text = String.trim(text)
    now_ms = Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))

    cond do
      not Map.has_key?(state.tabs, from_id) ->
        {:error, :unknown_from_tab}

      not Map.has_key?(state.tabs, to_id) ->
        {:error, :unknown_to_tab}

      from_id == to_id ->
        {:error, :same_tab}

      text == "" ->
        {:error, :empty_text}

      byte_size(text) > @max_text_bytes ->
        {:error, :text_too_large}

      duplicate_hop?(state.hops, from_id, to_id, text) ->
        {:error, :duplicate_hop}

      true ->
        seq = state.seq + 1
        tabs = ordered_tabs(state.tabs)
        index = Enum.find_index(tabs, &(&1.id == to_id)) || 0
        count = max(length(tabs), 1)

        hop = %{
          seq: seq,
          from: from_id,
          to: to_id,
          text: text,
          core: @core,
          session: @session,
          at_ms: now_ms,
          wall: Keyword.get(opts, :wall, DateTime.utc_now() |> DateTime.to_iso8601()),
          phase: frac(now_ms / @dance_period_ms + index / count)
        }

        hops = Enum.take(state.hops ++ [hop], -@max_hops)
        {:ok, hop, %{state | hops: hops, seq: seq}}
    end
  end

  defp duplicate_hop?([], _from_id, _to_id, _text), do: false

  defp duplicate_hop?(hops, from_id, to_id, text) do
    last = List.last(hops)
    last.from == from_id and last.to == to_id and last.text == text
  end

  defp inventory_view(chats, opts) do
    chats =
      chats
      |> Enum.filter(&is_map/1)
      |> Enum.map(fn chat ->
        %{
          id: to_string(chat["id"] || chat[:id] || ""),
          title: chat["title"] || chat[:title],
          main: (chat["main"] || chat[:main]) == true,
          archived: (chat["archived"] || chat[:archived]) == true
        }
      end)
      |> Enum.reject(&(&1.id == ""))

    %{
      declared: true,
      chats: chats,
      main_count: Enum.count(chats, & &1.main),
      side_count: Enum.count(chats, &(not &1.main)),
      at_ms: Keyword.get(opts, :now_ms, System.monotonic_time(:millisecond))
    }
  end

  defp main_chat?(inventory, chat_id) do
    chat_id == "main-chat" or
      Enum.any?(inventory.chats, &(&1.id == chat_id and &1.main))
  end

  defp corners_view(state) do
    screens =
      state.tabs
      |> ordered_tabs()
      |> Enum.filter(&(&1.kind == :external))
      |> Enum.map(fn tab ->
        chat_id = Map.get(tab, :chat_id)

        duplicate? =
          is_binary(chat_id) and
            Enum.count(state.tabs, fn {_id, other} -> Map.get(other, :chat_id) == chat_id end) > 1

        %{
          id: tab.id,
          slot: tab.slot,
          corner: Map.get(tab, :corner),
          team: Map.get(tab, :team),
          agent: Map.get(tab, :agent),
          bound: Map.get(tab, :bound, false),
          chat_id: chat_id,
          chat_title: Map.get(tab, :chat_title),
          chat_state:
            cond do
              is_nil(chat_id) -> "unassigned"
              duplicate? -> "duplicate"
              true -> "distinct"
            end
        }
      end)

    chat_ids = screens |> Enum.map(& &1.chat_id) |> Enum.reject(&is_nil/1)

    duplicate_chat_ids =
      chat_ids
      |> Enum.frequencies()
      |> Enum.filter(fn {_chat_id, count} -> count > 1 end)
      |> Enum.map(fn {chat_id, _count} -> chat_id end)

    %{
      screens: screens,
      distinct_chats: chat_ids |> Enum.uniq() |> length(),
      duplicate_chat_ids: duplicate_chat_ids,
      unassigned_corners: screens |> Enum.filter(&is_nil(&1.chat_id)) |> Enum.map(& &1.corner),
      ready_for_live_2v2: length(screens) == 4 and length(Enum.uniq(chat_ids)) == 4
    }
  end

  defp routing_view(state) do
    selected_tab =
      case state.routing.mode do
        :pinned -> state.routing.pinned_tab
        :follow_command -> state.routing.last_command_tab
      end

    selected = Map.get(state.tabs, selected_tab)

    Map.merge(state.routing, %{
      selected_tab: selected_tab,
      selected_kind: if(selected, do: selected.kind),
      selected_bound: if(selected, do: Map.get(selected, :bound, false), else: false),
      delivery_gate:
        cond do
          is_nil(selected) -> "awaiting_target"
          Map.get(selected, :bound, false) -> "bound"
          true -> "registered_unbound"
        end
    })
  end

  defp clear_routing_tab(routing, key, id) do
    if Map.get(routing, key) == id, do: Map.put(routing, key, nil), else: routing
  end

  defp free_slot(tabs, kind) do
    max = if kind == :external, do: @max_external, else: @max_internal
    used = for {_id, tab} <- tabs, tab.kind == kind, into: MapSet.new(), do: tab.slot
    Enum.find(1..max, fn slot -> not MapSet.member?(used, slot) end)
  end

  defp ordered_tabs(tabs) do
    tabs
    |> Map.values()
    |> Enum.sort_by(fn tab -> {kind_rank(tab.kind), tab.slot, tab.id} end)
  end

  defp kind_rank(:external), do: 0
  defp kind_rank(:internal), do: 1

  defp layout_cells(tabs, width, height, gap \\ 8) do
    count = length(tabs)

    if count == 0 do
      []
    else
      cols = best_cols(count, width, height, gap)
      rows = ceil(count / cols)
      cell_width = (width - gap * (cols + 1)) / cols
      cell_height = (height - gap * (rows + 1)) / rows

      tabs
      |> Enum.with_index()
      |> Enum.map(fn {tab, index} ->
        row = div(index, cols)
        col = rem(index, cols)
        in_row = min(cols, count - row * cols)
        row_width = in_row * cell_width + (in_row - 1) * gap
        x_offset = (width - row_width) / 2

        %{
          id: tab_id(tab),
          index: index,
          row: row,
          col: col,
          x: x_offset + col * (cell_width + gap),
          y: gap + row * (cell_height + gap),
          width: cell_width,
          height: cell_height
        }
      end)
    end
  end

  defp best_cols(count, width, height, gap) do
    Enum.min_by(1..count, fn cols ->
      rows = ceil(count / cols)
      cell_width = (width - gap * (cols + 1)) / cols
      cell_height = (height - gap * (rows + 1)) / rows
      aspect = if cell_height > 0, do: cell_width / cell_height, else: 0.0
      waste = (cols * rows - count) / (cols * rows)
      abs(:math.log(max(aspect, 0.01) / @cell_aspect)) + waste * 0.25
    end)
  end

  defp tab_id(%{id: id}), do: id
  defp tab_id(id) when is_binary(id), do: id

  defp frac(value), do: value - Float.floor(value)

  defp server(opts), do: Keyword.get(opts, :server, __MODULE__)
end
