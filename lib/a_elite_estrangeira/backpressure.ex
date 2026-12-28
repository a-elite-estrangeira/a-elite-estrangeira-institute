defmodule AEliteEstrangeira.Backpressure do
  @moduledoc false

  use GenServer

  require Logger

  alias AEliteEstrangeira.EtsRegistry

  @window_ms 1_000
  @table :a_elite_estrangeira_backpressure

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, %{}, Keyword.put_new(opts, :name, __MODULE__))
  end

  def check(operation \\ :default) do
    if :ets.whereis(@table) == :undefined do
      GenServer.call(__MODULE__, {:check, operation})
    else
      now = now_ms()
      bucket = Integer.floor_div(now, @window_ms)
      limit = limit_for(operation)
      :ets.insert(@table, {{:seen, operation}, true})

      count =
        :ets.update_counter(
          @table,
          {:count, operation, bucket},
          1,
          {{:count, operation, bucket}, 0}
        )

      if count == 1, do: :ets.delete(@table, {:count, operation, bucket - 2})

      if count <= limit do
        :ets.update_counter(@table, {:accepted, operation}, 1, {{:accepted, operation}, 0})
        mirror_counter(operation, :accepted)
        :ok
      else
        :ets.update_counter(@table, {:shed, operation}, 1, {{:shed, operation}, 0})
        mirror_counter(operation, :shed)
        retry = (bucket + 1) * @window_ms - now
        Logger.warning("backpressure shed operation=#{operation} retry_after_ms=#{retry}")
        {:shed, retry}
      end
    end
  end

  def set_limit(n) when is_integer(n), do: set_limit(:default, n)

  def set_limit(operation, n) when is_atom(operation) and is_integer(n) do
    GenServer.call(__MODULE__, {:set_limit, operation, n |> max(1) |> min(10_000)})
  end

  def status(operation \\ :default) do
    now = now_ms()
    bucket = Integer.floor_div(now, @window_ms)

    %{
      limit: limit_for(operation),
      count: counter({:count, operation, bucket}),
      shed_until: nil,
      window_start: bucket * @window_ms,
      accepted_count: counter({:accepted, operation}),
      shed_count: counter({:shed, operation}),
      now_ms: now
    }
  end

  def status_all do
    ops =
      if :ets.whereis(@table) == :undefined do
        %{}
      else
        @table
        |> :ets.select([{{{:seen, :"$1"}, :_}, [], [:"$1"]}])
        |> Map.new(fn operation -> {operation, status(operation)} end)
      end

    Map.put(ops, :now_ms, now_ms())
  end

  def reset(operation \\ :all) do
    GenServer.call(__MODULE__, {:reset, operation})
  end

  @impl true
  def init(_) do
    if :ets.whereis(@table) == :undefined do
      :ets.new(@table, [
        :named_table,
        :public,
        :set,
        write_concurrency: true,
        read_concurrency: true
      ])
    end

    {:ok, %{}}
  end

  @impl true
  def handle_call({:check, operation}, _from, state) do
    {:reply, check(operation), state}
  end

  def handle_call({:set_limit, operation, n}, _from, state) do
    :ets.insert(@table, {{:limit, operation}, n})
    bucket = Integer.floor_div(now_ms(), @window_ms)
    :ets.delete(@table, {:count, operation, bucket})
    :ets.delete(@table, {:accepted, operation})
    :ets.delete(@table, {:shed, operation})
    {:reply, :ok, state}
  end

  def handle_call({:reset, :all}, _from, state) do
    :ets.delete_all_objects(@table)
    {:reply, :ok, state}
  end

  def handle_call({:reset, operation}, _from, state) do
    bucket = Integer.floor_div(now_ms(), @window_ms)
    :ets.delete(@table, {:limit, operation})
    :ets.delete(@table, {:count, operation, bucket})
    :ets.delete(@table, {:accepted, operation})
    :ets.delete(@table, {:shed, operation})
    {:reply, :ok, state}
  end

  defp limit_for(operation) do
    if :ets.whereis(@table) == :undefined do
      default_limit(operation)
    else
      case :ets.lookup(@table, {:limit, operation}) do
        [{_, limit}] -> limit
        [] -> default_limit(operation)
      end
    end
  end

  defp counter(key) do
    if :ets.whereis(@table) == :undefined do
      0
    else
      case :ets.lookup(@table, key) do
        [{_, value}] -> value
        [] -> 0
      end
    end
  end

  defp mirror_counter(operation, kind) do
    _ = EtsRegistry.incr(EtsRegistry, "backpressure:#{operation}:#{kind}")
    :ok
  end

  defp now_ms, do: System.monotonic_time(:millisecond)

  defp default_limit(:js_error), do: 10
  defp default_limit(:live_socket), do: 100
  defp default_limit(:page), do: 100
  defp default_limit(:dwb_monitoring), do: 100
  defp default_limit(:session_alert), do: 100

  defp default_limit(_operation) do
    case System.get_env("A_ELITE_ESTRANGEIRA_MAX_RPS") do
      nil ->
        2_000

      value ->
        case Integer.parse(value) do
          {n, ""} -> n |> max(1) |> min(10_000)
          _ -> 2_000
        end
    end
  end
end
