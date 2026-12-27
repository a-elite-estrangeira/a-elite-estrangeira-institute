defmodule AEliteEstrangeira.SurfaceBackend do
  @moduledoc false

  use GenServer

  @snapshot_ttl_ms 300_000

  def start_link(_opts) do
    GenServer.start_link(__MODULE__, %{snapshots: %{}, surfaces: %{}, monitors: %{}},
      name: __MODULE__
    )
  end

  def put_snapshot(section, snapshot) when is_atom(section) and is_map(snapshot) do
    GenServer.cast(
      __MODULE__,
      {:put_snapshot, section,
       snapshot
       |> Map.put(:updated_at, timestamp())
       |> Map.put(:updated_at_ms, System.monotonic_time(:millisecond))}
    )
  end

  def snapshot(section) when is_atom(section) do
    GenServer.call(__MODULE__, {:snapshot, section})
  end

  def register(section, pid \\ self()) when is_atom(section) and is_pid(pid) do
    GenServer.call(__MODULE__, {:register, section, pid})
  end

  def surface_open?(section) when is_atom(section) do
    GenServer.call(__MODULE__, {:surface_open?, section})
  end

  @impl true
  def init(state), do: {:ok, state}

  @impl true
  def handle_cast({:put_snapshot, section, snapshot}, state) do
    {:noreply, put_in(state, [:snapshots, section], snapshot)}
  end

  @impl true
  def handle_call({:snapshot, section}, _from, state) do
    snapshot = Map.get(state.snapshots, section)

    fresh? =
      is_map(snapshot) and
        System.monotonic_time(:millisecond) - Map.get(snapshot, :updated_at_ms, 0) <=
          @snapshot_ttl_ms

    if fresh? do
      {:reply, Map.delete(snapshot, :updated_at_ms), state}
    else
      {:reply, nil, %{state | snapshots: Map.delete(state.snapshots, section)}}
    end
  end

  def handle_call({:register, section, pid}, _from, state) do
    state =
      case Map.get(state.monitors, section) do
        {^pid, _ref} ->
          state

        {_old_pid, old_ref} ->
          Process.demonitor(old_ref, [:flush])
          put_in(state, [:monitors, section], {pid, Process.monitor(pid)})

        nil ->
          put_in(state, [:monitors, section], {pid, Process.monitor(pid)})
      end

    {:reply, :ok, put_in(state, [:surfaces, section], pid)}
  end

  def handle_call({:surface_open?, section}, _from, state) do
    open? =
      case Map.get(state.surfaces, section) do
        pid when is_pid(pid) -> Process.alive?(pid)
        _ -> false
      end

    {:reply, open?, state}
  end

  @impl true
  def handle_info({:DOWN, ref, :process, pid, _reason}, state) do
    sections =
      for {section, {^pid, ^ref}} <- state.monitors, do: section

    state =
      Enum.reduce(sections, state, fn section, acc ->
        %{
          acc
          | surfaces: Map.delete(acc.surfaces, section),
            snapshots: Map.delete(acc.snapshots, section),
            monitors: Map.delete(acc.monitors, section)
        }
      end)

    {:noreply, state}
  end

  def handle_info(_message, state), do: {:noreply, state}

  defp timestamp do
    DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
  end
end
