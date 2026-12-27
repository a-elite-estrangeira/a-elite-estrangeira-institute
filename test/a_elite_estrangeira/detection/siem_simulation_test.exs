defmodule AEliteEstrangeira.Detection.SiemSimulationTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Detection.SiemDispatcher

  @users [
    %{id: "u1", name: "Operator One", status: "active"},
    %{id: "u2", name: "Operator Two", status: "active"},
    %{id: "u3", name: "Operator Three", status: "paused"},
    %{id: "u1", name: "Duplicate", status: "active"}
  ]

  defp row(type, severity, opts \\ []) do
    %{
      type: type,
      severity: severity,
      files: Keyword.get(opts, :files, 2),
      lines: Keyword.get(opts, :lines, 10),
      sla: "15 min",
      action: "revoke session",
      state: Keyword.get(opts, :state, "observed"),
      acknowledged_at: Keyword.get(opts, :ack),
      folder: "C:/secret/source",
      path: "secret/cookies.log"
    }
  end

  test "simulates deliveries only to active unique users" do
    result = SiemDispatcher.simulate([row("Cookies", "critical")], @users)
    assert result.mode == "simulation"
    assert result.recipients == 2
    assert length(result.deliveries) == 2
    assert Enum.all?(result.deliveries, &(&1.status == "simulated"))
  end

  test "minimum severity filters low and medium by default threshold" do
    result =
      SiemDispatcher.simulate(
        [row("History", "low"), row("Information", "medium"), row("Autofill", "high")],
        @users,
        min_severity: "high"
      )

    assert Enum.map(result.alerts, & &1.type) == ["Autofill"]
  end

  test "deduplicates same type severity and state" do
    result =
      SiemDispatcher.simulate(
        [row("Cookies", "critical"), row("Cookies", "critical"), row("Passwords", "critical")],
        @users
      )

    assert length(result.alerts) == 2
  end

  test "closed states are skipped and acknowledged non-critical is skipped" do
    result =
      SiemDispatcher.simulate(
        [
          row("Cookies", "critical", state: "eradicated"),
          row("Autofill", "high", ack: "2026-12-27T00:00:00Z"),
          row("Passwords", "critical", ack: "2026-12-27T00:00:00Z")
        ],
        @users
      )

    assert Enum.map(result.alerts, & &1.type) == ["Passwords"]
  end

  test "message never reveals log source" do
    result = SiemDispatcher.simulate([row("Cookies", "critical")], @users)
    refute result.message =~ "secret"
    refute result.message =~ "C:/"
    refute result.message =~ "cookies.log"
    assert result.message =~ "Cookies: critical, 2 files, 10 lines"
    assert result.message =~ "Source details are withheld"
  end

  test "empty detection produces no deliveries" do
    result = SiemDispatcher.simulate([], @users)
    assert result.deliveries == []
    assert result.message =~ "no alert"
  end

  test "all severities sort critical first" do
    result =
      SiemDispatcher.simulate(
        [row("History", "low"), row("Cookies", "critical"), row("Autofill", "high")],
        @users,
        min_severity: "low"
      )

    assert Enum.map(result.alerts, & &1.severity) == ["critical", "high", "low"]
  end
end
