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
  end
end
