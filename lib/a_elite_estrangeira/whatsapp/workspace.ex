defmodule AEliteEstrangeira.Whatsapp.Workspace do
  @moduledoc false

  alias AEliteEstrangeira.Detection.SiemDispatcher

  @users [
    %{id: "user-operator-1", name: "Operator One", role: "owner", status: "active", contact_hash: "sim-user-1", message_count: 0},
    %{id: "user-operator-2", name: "Operator Two", role: "analyst", status: "active", contact_hash: "sim-user-2", message_count: 0},
    %{id: "user-operator-3", name: "Operator Three", role: "viewer", status: "paused", contact_hash: "sim-user-3", message_count: 0}
  ]

  @channels [
    %{id: "channel-alerts", name: "Security Alerts", kind: "channel", automation: true, members: 3},
    %{id: "channel-briefing", name: "Daily Briefing", kind: "channel", automation: false, members: 2}
  ]

  @communities [
    %{id: "community-operations", name: "Operations", kind: "community", automation: true, members: 3}
  ]

  @groups [
    %{id: "group-response", name: "Incident Response", kind: "group", automation: true, members: 2},
    %{id: "group-review", name: "Weekly Review", kind: "group", automation: false, members: 3}
  ]

  def users, do: @users
  def channels, do: @channels
  def communities, do: @communities
  def groups, do: @groups

  def overview do
    %{
      mode: "simulation",
      connected: false,
      users: @users,
      channels: @channels,
      communities: @communities,
      groups: @groups
    }
  end

  def toggle_automation(items, id) when is_list(items) do
    Enum.map(items, fn item ->
      if item.id == id, do: %{item | automation: not item.automation}, else: item
    end)
  end

  def add_user(users, name) when is_list(users) and is_binary(name) do
    name = String.trim(name)

    if name == "" do
      {:error, :empty_name}
    else
      id = "user-sim-#{length(users) + 1}"

      {:ok,
       users ++
         [
           %{
             id: id,
             name: name,
             role: "viewer",
             status: "active",
             contact_hash: "sim-#{id}",
             message_count: 0
           }
         ]}
    end
  end

  def sample_detection do
    [
      %{
        type: "Cookies",
        severity: "critical",
        files: 3,
        lines: 42,
        sla: "15 min",
        action: "revoke session",
        state: "observed",
        owner: "unassigned",
        acknowledged_at: nil
      },
      %{
        type: "History",
        severity: "low",
        files: 1,
        lines: 8,
        sla: "24 h",
        action: "record",
        state: "observed",
        owner: "unassigned",
        acknowledged_at: nil
      }
    ]
  end

  def preview(detection \\ sample_detection(), users \\ @users, basis \\ :sample) do
    SiemDispatcher.simulate(detection, users, min_severity: "high", basis: basis)
  end
end
