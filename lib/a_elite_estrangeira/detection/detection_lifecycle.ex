defmodule AEliteEstrangeira.Detection.DetectionLifecycle do
  @moduledoc false

  @states [
    "observed",
    "validated",
    "correlated",
    "notified",
    "revocation_requested",
    "revoked",
    "swept",
    "eradicated",
    "monitored_for_recurrence"
  ]

  @severities %{
    "cookies" => %{severity: "critical", sla: "15 min", action: "revoke session"},
    "passwords" => %{severity: "critical", sla: "15 min", action: "force reset"},
    "autofill" => %{severity: "high", sla: "1 h", action: "notify owner"},
    "google_accounts" => %{severity: "high", sla: "1 h", action: "notify owner"},
    "information" => %{severity: "medium", sla: "4 h", action: "record"},
    "domain_detect" => %{severity: "medium", sla: "4 h", action: "record"}
  }

  @default %{severity: "low", sla: "24 h", action: "record"}

  @sla_by_severity %{
    "critical" => "15 min",
    "high" => "1 h",
    "medium" => "4 h",
    "low" => "24 h"
  }

  def states, do: @states

  def initial_state, do: "observed"

  def for_type(type) do
    Map.get(@severities, normalize_type(type), @default)
  end

  def known_type?(type), do: Map.has_key?(@severities, normalize_type(type))

  def sla_for(severity), do: Map.get(@sla_by_severity, to_string(severity), "24 h")

  def normalize_type(type) do
    type
    |> to_string()
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "_")
    |> String.trim("_")
    |> alias_type()
  end

  defp alias_type("cookie"), do: "cookies"
  defp alias_type("password"), do: "passwords"
  defp alias_type(type), do: type

  def next_state(state) do
    case Enum.find_index(@states, &(&1 == state)) do
      nil -> state
      index -> Enum.at(@states, index + 1, state)
    end
  end

  def status_for(state) when state in ["revoked", "swept"], do: "REVOKED"

  def status_for(state) when state in ["eradicated", "monitored_for_recurrence"],
    do: "CLOSED"

  def status_for(_state), do: "PENDING_REVOCATION"

  def normalize_state(value) do
    case to_string(value || "") do
      state when state in @states -> state
      "PENDING_REVOCATION" -> "observed"
      "REVOKED" -> "revoked"
      "CLOSED" -> "monitored_for_recurrence"
      _ -> "observed"
    end
  end

  def transition(row, now \\ DateTime.utc_now()) do
    at = DateTime.to_iso8601(now)
    state = next_state(normalize_state(Map.get(row, :state)))
    transitions = Map.get(row, :transitions) || []

    row
    |> Map.put(:state, state)
    |> Map.put(:status, status_for(state))
    |> Map.put(:transitions, transitions ++ [%{state: state, at: at}])
    |> Map.put(:updated_at, at)
    |> Map.put_new(:owner, "unassigned")
    |> Map.put_new(:acknowledged_at, nil)
  end

  def acknowledge(row, now \\ DateTime.utc_now()) do
    at = DateTime.to_iso8601(now)

    row
    |> Map.put(:acknowledged_at, Map.get(row, :acknowledged_at) || at)
    |> Map.put(:updated_at, at)
    |> Map.put_new(:owner, "unassigned")
    |> Map.put_new(:transitions, [])
  end
end
