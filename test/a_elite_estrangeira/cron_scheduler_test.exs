defmodule AEliteEstrangeira.CronSchedulerTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.CronScheduler

  test "parses the shared interval format" do
    assert CronScheduler.interval_ms("10s") == 10_000
    assert CronScheduler.interval_ms("30m") == 1_800_000
    assert CronScheduler.interval_ms("24h") == 86_400_000
    assert CronScheduler.interval_ms("daily") == nil
  end

  test "routes every enabled declaration to an owner" do
    root = Path.expand("../..", __DIR__)
    {:ok, pid} = CronScheduler.start_link(root: root, name: :cron_scheduler_test)
    status = CronScheduler.status(pid)

    enabled = Enum.filter(status.jobs, & &1.enabled)
    assert length(enabled) == 7
    assert Enum.all?(enabled, & &1.routed)
    GenServer.stop(pid)
  end

  test "daily and runonce delays, budget and reload" do
    now = ~U[2026-12-30 12:00:00Z]
    assert CronScheduler.next_delay_ms(%{kind: "daily", time: "14:00:07"}, now) == 7_207_000
    assert CronScheduler.next_delay_ms(%{kind: "daily", time: "11:00:00"}, now) == 82_800_000
    assert CronScheduler.next_delay_ms(%{kind: "runonce", at: "2026-12-30T12:05:00"}, now) == 300_000
    assert CronScheduler.runs_per_day(%{kind: "interval", every: "5m"}) == 288

    refute CronScheduler.within_budget?([
             %{enabled: true, dir: "cron.d", mode: "task", id: "fast", kind: "interval", every: "5m"}
           ])

    root = Path.expand("../..", __DIR__)
    {:ok, pid} = CronScheduler.start_link(root: root, name: :cron_scheduler_reload_test)
    assert CronScheduler.reload(pid).within_budget
    GenServer.stop(pid)
  end
end
