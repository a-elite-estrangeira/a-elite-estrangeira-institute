defmodule AEliteEstrangeira.CronDeclarationsTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.CronDeclarations

  test "reads the declared schedules in the shared frontmatter format" do
    root = Path.expand("../..", __DIR__)
    declarations = CronDeclarations.list(root)

    assert Enum.map(declarations, & &1.id) == [
             "agentic-feature-tour",
             "alerts",
             "alerts-log-volume",
             "database-boot",
             "ets-sweep",
             "filesystem-divergence-watch",
             "filesystem-watch",
             "memory-log",
             "mission-heartbeat"
           ]

    assert Enum.all?(declarations, & &1.name_matches)
    assert Enum.find(declarations, &(&1.id == "alerts")).every == "10s"
    assert Enum.find(declarations, &(&1.id == "filesystem-watch")).every == "30s"
    assert Enum.find(declarations, &(&1.id == "memory-log")).enabled == false
    assert Enum.all?(declarations, & &1.valid)
  end

  test "archive, remove and quarantine move the declaration" do
    root = Path.join(System.tmp_dir!(), "cron-decl-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "workspace/cron.d/minutely"))
    path = Path.join(root, "workspace/cron.d/minutely/x__interval@5m.md")
    File.write!(path, "broken")
    assert {:ok, archived} = CronDeclarations.archive(root, "cron.d", path)
    assert File.exists?(archived)
    refute File.exists?(path)
    assert {:ok, invalid} = CronDeclarations.quarantine(root, "cron.d", archived)
    assert invalid =~ "_invalid"
    File.rm_rf!(root)
  end
end
