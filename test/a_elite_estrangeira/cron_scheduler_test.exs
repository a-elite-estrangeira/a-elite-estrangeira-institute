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
    assert length(enabled) == 6
    assert Enum.all?(enabled, & &1.routed)
    GenServer.stop(pid)
  end
end
