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

  def hops(opts \\ []), do: GenServer.call(server(opts), :hops)

  def broadcast_emergency(text, opts \\ []) when is_binary(text) do
    GenServer.call(server(opts), {:broadcast_notice, "emergency_stop", text, opts})
  end

  def broadcast_notice(kind, text, opts \\ [])
      when is_binary(kind) and is_binary(text) do
    GenServer.call(server(opts), {:broadcast_notice, kind, text, opts})
  end

  def notices(opts \\ []), do: GenServer.call(server(opts), :notices)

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
       launched_on_boot: launched_on_boot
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
    %{
      id: id,
      kind: kind,
      slot: slot,
      core: @core,
      session: @session,
      url: url,
      opened_at_ms: now_ms,
      last_seen_ms: now_ms
    }
  end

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
            tab = %{tab | url: Keyword.get(opts, :url, tab.url), last_seen_ms: now_ms}
            {:reply, {:ok, tab}, put_in(state, [:tabs, id], tab)}

          %{} = tab ->
            move_tab(state, tab, kind, opts, now_ms)

          nil ->
            case free_slot(state.tabs, kind) do
              nil ->
                {:reply, {:error, :kind_full}, state}

              slot ->
                tab = %{
                  id: id,
                  kind: kind,
                  slot: slot,
                  core: @core,
                  session: @session,
                  url: Keyword.get(opts, :url),
                  opened_at_ms: now_ms,
                  last_seen_ms: now_ms
                }

                {:reply, {:ok, tab}, put_in(state, [:tabs, id], tab)}
            end
        end
    end
  end

  def handle_call({:close_tab, id}, _from, state) do
    if Map.has_key?(state.tabs, id) do
      {:reply, :ok, %{state | tabs: Map.delete(state.tabs, id)}}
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

  defp move_tab(state, tab, kind, opts, now_ms) do
    others = Map.delete(state.tabs, tab.id)

    case free_slot(others, kind) do
      nil ->
        {:reply, {:error, :kind_full}, state}

      slot ->
        tab = %{
          tab
          | kind: kind,
            slot: slot,
            url: Keyword.get(opts, :url, tab.url),
            last_seen_ms: now_ms
        }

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
