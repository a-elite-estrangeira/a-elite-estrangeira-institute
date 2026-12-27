defmodule AEliteEstrangeira.SurfaceBackend do
  @moduledoc false

  use Agent

  def start_link(_opts) do
    Agent.start_link(fn -> %{snapshots: %{}, surfaces: %{}} end, name: __MODULE__)
  end

  def put_snapshot(section, snapshot) when is_atom(section) and is_map(snapshot) do
    Agent.update(__MODULE__, fn state ->
      put_in(state, [:snapshots, section], Map.put(snapshot, :updated_at, timestamp()))
    end)
  end

  def snapshot(section) when is_atom(section) do
    Agent.get(__MODULE__, fn state -> Map.get(state.snapshots, section) end)
  end

  def register(section, pid \\ self()) when is_atom(section) and is_pid(pid) do
    Agent.update(__MODULE__, fn state -> put_in(state, [:surfaces, section], pid) end)
  end

  def surface_open?(section) when is_atom(section) do
    case Agent.get(__MODULE__, fn state -> Map.get(state.surfaces, section) end) do
      pid when is_pid(pid) -> Process.alive?(pid)
      _ -> false
    end
  end

  defp timestamp do
    DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601()
  end
end
