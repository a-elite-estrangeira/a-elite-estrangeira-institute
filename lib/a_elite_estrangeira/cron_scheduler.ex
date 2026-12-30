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
    "filesystem-divergence-watch" => {AEliteEstrangeira.HookWatcher, :poll_enabled},
    "usage-watch" => {AEliteEstrangeira.HookWatcher, :poll_enabled}
  }

  @daily_budget 200
  @treasury_tokens 600_000_000

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def status(server \\ __MODULE__) do
    GenServer.call(server, :status)
  catch
    :exit, _ -> %{state: "absent", jobs: []}
  end

  def reload(server \\ __MODULE__) do
    GenServer.call(server, :reload)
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

  def interval_ms(_every), do: nil

  def runs_per_day(%{kind: "interval", every: every}) do
    case interval_ms(every) do
      nil -> 0
      ms -> div(86_400_000, ms)
    end
  end

  def runs_per_day(%{kind: "daily"}), do: 1
  def runs_per_day(%{kind: "runonce"}), do: 1
  def runs_per_day(_job), do: 0

  def frontier_crossings_per_day(latest) when is_binary(latest) do
    case Regex.run(~r/([0-9.]+)k in/, latest) do
      [_, amount] ->
        per_crossing = round(String.to_float(amount) * 1000)
        if per_crossing > 0, do: div(@treasury_tokens, per_crossing), else: nil

      _ ->
        nil
    end
  end

  def frontier_crossings_per_day(_latest), do: nil

  def within_budget?(jobs) do
    jobs
    |> Enum.filter(&(&1.enabled and &1.dir == "cron.d" and &1.mode == "task" and not Map.has_key?(@routes, &1.id)))
    |> Enum.map(&runs_per_day/1)
    |> Enum.sum()
    |> Kernel.<=(@daily_budget)
  end

  def next_delay_ms(job, now \\ DateTime.utc_now())

  def next_delay_ms(%{kind: "interval", every: every}, _now), do: interval_ms(every)

  def next_delay_ms(%{kind: "daily", time: time}, now) do
    with [hour, minute, second] <- parse_time(time) do
      today = DateTime.new!(DateTime.to_date(now), Time.new!(hour, minute, second), "Etc/UTC")
      target = if DateTime.compare(today, now) == :gt, do: today, else: DateTime.add(today, 86_400, :second)
      DateTime.diff(target, now, :millisecond)
    else
      _ -> nil
    end
  end

  def next_delay_ms(%{kind: "runonce", at: at}, now) do
    case DateTime.from_iso8601(to_string(at) <> "Z") do
      {:ok, target, _} -> max(DateTime.diff(target, now, :millisecond), 0)
      _ -> nil
    end
  end

  def next_delay_ms(_job, _now), do: nil

  defp parse_time(time) do
    parts = time |> to_string() |> String.split(":") |> Enum.map(&String.to_integer/1)
    if length(parts) == 2, do: parts ++ [0], else: parts
  rescue
    _ -> []
  end

  @impl true
  def init(opts) do
    root = Keyword.get(opts, :root) || FilesystemWatch.find_root(opts)
    {:ok, load(root)}
  end

  defp load(root) do
    jobs = if root, do: CronDeclarations.list(root), else: []

    if root do
      Enum.each(jobs, fn job ->
        if not job.valid, do: CronDeclarations.quarantine(root, job.dir, job.path)
      end)
    end

    jobs = Enum.filter(jobs, & &1.valid)
    accepted = if within_budget?(jobs), do: jobs, else: Enum.map(jobs, &%{&1 | enabled: false})

    timers =
      for job <- accepted,
          job.enabled,
          Map.has_key?(@routes, job.id),
          delay = next_delay_ms(job),
          delay != nil,
          into: %{} do
        {job.id, Process.send_after(self(), {:fire, job.id}, delay)}
      end

    %{root: root, jobs: accepted, timers: timers, fired: %{}, within_budget: within_budget?(jobs)}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, status_map(state), state}
  end

  def handle_call(:reload, _from, state) do
    Enum.each(state.timers, fn {_id, timer} -> Process.cancel_timer(timer) end)
    new_state = %{load(state.root) | fired: state.fired}
    {:reply, status_map(new_state), new_state}
  end

  defp status_map(state) do
    jobs =
      Enum.map(state.jobs, fn job ->
        %{
          id: job.id,
          enabled: job.enabled,
          kind: job.kind,
          every: job.every,
          owner: job.owner,
          routed: Map.has_key?(@routes, job.id),
          runs_per_day: runs_per_day(job),
          fired: Map.get(state.fired, job.id, 0)
        }
      end)

    %{state: "ready", jobs: jobs, within_budget: state.within_budget}
  end

  @impl true
  def handle_info({:fire, id}, state) do
    job = Enum.find(state.jobs, &(&1.id == id))
    {owner, message} = @routes[id]

    if pid = Process.whereis(owner), do: send(pid, message)

    timers =
      case job.kind do
        "runonce" ->
          Map.delete(state.timers, id)

        _ ->
          Map.put(state.timers, id, Process.send_after(self(), {:fire, id}, next_delay_ms(job)))
      end

    {:noreply,
     %{state | timers: timers, fired: Map.update(state.fired, id, 1, &(&1 + 1))}}
  end
end
