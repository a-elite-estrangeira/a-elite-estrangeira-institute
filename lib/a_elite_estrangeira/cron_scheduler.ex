defmodule AEliteEstrangeira.CronScheduler do
  use GenServer

  alias AEliteEstrangeira.CronDeclarations
  alias AEliteEstrangeira.FilesystemWatch

  @routes %{
    "alerts" => {AEliteEstrangeira.Alerts, :check},
    "alerts-log-volume" => {AEliteEstrangeira.Alerts, :check_log_volume},
    "ets-sweep" => {AEliteEstrangeira.EtsRegistry, :sweep},
    "filesystem-watch" => {AEliteEstrangeira.FilesystemWatch, :scan},
    "mission-heartbeat" => {AEliteEstrangeira.MissionHeartbeat, :heartbeat},
    "database-boot" => {AEliteEstrangeira.DatabaseBoot, :boot},
    "filesystem-divergence-watch" => {AEliteEstrangeira.HookWatcher, :poll_enabled}
  }

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def status(server \\ __MODULE__) do
    GenServer.call(server, :status)
  catch
    :exit, _ -> %{state: "absent", jobs: []}
  end

  def interval_ms(every) when is_binary(every) do
    case Regex.run(~r/^(\d+)(s|m|h)$/, every) do
      [_, amount, unit] ->
        factor = %{"s" => 1_000, "m" => 60_000, "h" => 3_600_000}[unit]
        String.to_integer(amount) * factor

      _ ->
        nil
    end
  end

  @impl true
  def init(opts) do
    root = Keyword.get(opts, :root) || FilesystemWatch.find_root(opts)
    jobs = if root, do: CronDeclarations.list(root), else: []

    timers =
      for job <- jobs, job.enabled, job.kind == "interval", Map.has_key?(@routes, job.id),
          into: %{} do
        {job.id, Process.send_after(self(), {:fire, job.id}, interval_ms(job.every))}
      end

    {:ok, %{root: root, jobs: jobs, timers: timers, fired: %{}}}
  end

  @impl true
  def handle_call(:status, _from, state) do
    jobs =
      Enum.map(state.jobs, fn job ->
        %{
          id: job.id,
          enabled: job.enabled,
          every: job.every,
          owner: job.owner,
          routed: Map.has_key?(@routes, job.id),
          fired: Map.get(state.fired, job.id, 0)
        }
      end)

    {:reply, %{state: "ready", jobs: jobs}, state}
  end

  @impl true
  def handle_info({:fire, id}, state) do
    job = Enum.find(state.jobs, &(&1.id == id))
    {owner, message} = @routes[id]

    if pid = Process.whereis(owner), do: send(pid, message)

    timer = Process.send_after(self(), {:fire, id}, interval_ms(job.every))

    {:noreply,
     %{
       state
       | timers: Map.put(state.timers, id, timer),
         fired: Map.update(state.fired, id, 1, &(&1 + 1))
     }}
  end
end
