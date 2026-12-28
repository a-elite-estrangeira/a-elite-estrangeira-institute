defmodule AEliteEstrangeira.DatabaseBoot do
  @moduledoc false

  use GenServer

  require Logger

  alias AEliteEstrangeira.OperatorTool

  @max_attempts 3
  @retry_ms 30_000
  @default_timeout_s 240

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def status(server \\ __MODULE__) do
    GenServer.call(server, :status)
  catch
    :exit, _ -> %{state: "absent", configured: configured?(), attempts: 0}
  end

  def ready?(server \\ __MODULE__) do
    status(server).state == "ready"
  end

  def ensure_started(server \\ __MODULE__) do
    GenServer.cast(server, :ensure_started)
  catch
    :exit, _ -> :ok
  end

  def configured? do
    System.get_env("ELITE_DATABASE_DISABLED") != "1" and
      System.get_env("ELITE_DATABASE_SERVICE") not in [nil, ""]
  end

  @env_names [
    "ELITE_DATABASE_SERVICE",
    "ELITE_DATABASE_CLIENT",
    "ELITE_DATABASE_INSTANCE_SERVICE",
    "ELITE_DATABASE_LISTENER_SERVICE",
    "ELITE_DATABASE_DISABLED"
  ]

  def hydrate_env do
    if match?({:win32, _}, :os.type()) do
      Enum.each(@env_names, fn name ->
        if System.get_env(name) in [nil, ""] do
          case registry_value(name) do
            nil -> :ok
            value -> System.put_env(name, value)
          end
        end
      end)
    end

    :ok
  end

  def parse_registry_value(output, name) do
    output
    |> String.split("\n")
    |> Enum.find_value(fn line ->
      case Regex.run(~r/^\s*#{name}\s+REG_\w+\s+(.+?)\s*$/, line) do
        [_, value] -> value
        _ -> nil
      end
    end)
  end

  defp registry_value(name) do
    case System.cmd("reg", ["query", "HKCU\\Environment", "/v", name],
           stderr_to_stdout: true) do
      {output, 0} -> parse_registry_value(output, name)
      _ -> nil
    end
  rescue
    _ -> nil
  end

  @impl true
  def init(opts) do
    hydrate_env()

    state = %{
      state: if(configured?(), do: "starting", else: "disabled"),
      configured: configured?(),
      attempts: 0,
      already_running: nil,
      started_services: [],
      schema: nil,
      elapsed_ms: nil,
      error: nil,
      boot_started_at: nil,
      ready_at: nil,
      runner: Keyword.get(opts, :runner, &OperatorTool.run/3),
      timeout_s: Keyword.get(opts, :timeout_s, @default_timeout_s),
      autostart: Keyword.get(opts, :autostart, configured?())
    }

    if state.autostart, do: send(self(), :boot)
    {:ok, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, public(state), state}
  end

  @impl true
  def handle_cast(:ensure_started, %{state: state_name} = state)
      when state_name in ["ready", "starting"] do
    {:noreply, state}
  end

  def handle_cast(:ensure_started, state) do
    if state.configured do
      send(self(), :boot)
      {:noreply, %{state | state: "starting", attempts: 0, error: nil}}
    else
      {:noreply, state}
    end
  end

  @impl true
  def handle_info(:boot, state) do
    parent = self()
    runner = state.runner
    timeout_s = state.timeout_s

    Task.start(fn ->
      result =
        runner.("database_start", %{timeout_s: timeout_s}, (timeout_s + 30) * 1000)

      send(parent, {:boot_result, result})
    end)

    {:noreply,
     %{
       state
       | state: "starting",
         attempts: state.attempts + 1,
         boot_started_at: DateTime.utc_now() |> DateTime.to_iso8601()
     }}
  end

  def handle_info({:boot_result, {:ok, %{"ok" => true, "state" => "ready"} = result}}, state) do
    Logger.info(
      "database ready elapsed_ms=#{result["elapsed_ms"]} " <>
        "already_running=#{result["already_running"]}"
    )

    {:noreply,
     %{
       state
       | state: "ready",
         already_running: result["already_running"],
         started_services: List.wrap(result["started"]),
         schema: result["schema"],
         elapsed_ms: result["elapsed_ms"],
         error: nil,
         ready_at: DateTime.utc_now() |> DateTime.to_iso8601()
     }}
  end

  def handle_info({:boot_result, result}, state) do
    error = boot_error(result)
    Logger.warning("database boot failed attempt=#{state.attempts} error=#{error}")

    if state.attempts < @max_attempts do
      Process.send_after(self(), :boot, @retry_ms)
      {:noreply, %{state | state: "starting", error: error}}
    else
      {:noreply, %{state | state: "failed", error: error}}
    end
  end

  def handle_info(_message, state), do: {:noreply, state}

  @impl true
  def terminate(_reason, state) do
    Logger.info("database boot stopping with institute; database left running state=#{state.state}")
    :ok
  end

  defp public(state) do
    %{
      state: state.state,
      configured: state.configured,
      attempts: state.attempts,
      already_running: state.already_running,
      started_services: state.started_services,
      schema: state.schema,
      elapsed_ms: state.elapsed_ms,
      error: state.error,
      boot_started_at: state.boot_started_at,
      ready_at: state.ready_at,
      timeout_s: state.timeout_s
    }
  end

  defp boot_error({:ok, %{"error" => error}}) when is_binary(error),
    do: String.slice(error, 0, 300)

  defp boot_error({:ok, _result}), do: "database did not reach ready state"
  defp boot_error({:error, reason}), do: reason |> to_string() |> String.slice(0, 300)
  defp boot_error(_result), do: "database boot failed"
end
