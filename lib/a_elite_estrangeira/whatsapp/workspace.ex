defmodule AEliteEstrangeira.Whatsapp.Workspace do
  @moduledoc false

  alias AEliteEstrangeira.Detection.SiemDispatcher

  @users [
    %{
      id: "user-operator-1",
      name: "Operator One",
      role: "owner",
      status: "active",
      contact_hash: "sim-user-1",
      message_count: 0
    },
    %{
      id: "user-operator-2",
      name: "Operator Two",
      role: "analyst",
      status: "active",
      contact_hash: "sim-user-2",
      message_count: 0
    },
    %{
      id: "user-operator-3",
      name: "Operator Three",
      role: "viewer",
      status: "paused",
      contact_hash: "sim-user-3",
      message_count: 0
    }
  ]

  @channels [
    %{
      id: "channel-alerts",
      name: "Security Alerts",
      kind: "channel",
      automation: true,
      members: 3
    },
    %{
      id: "channel-briefing",
      name: "Daily Briefing",
      kind: "channel",
      automation: false,
      members: 2
    }
  ]

  @communities [
    %{
      id: "community-operations",
      name: "Operations",
      kind: "community",
      automation: true,
      members: 3
    }
  ]

  @groups [
    %{
      id: "group-response",
      name: "Incident Response",
      kind: "group",
      automation: true,
      members: 2
    },
    %{id: "group-review", name: "Weekly Review", kind: "group", automation: false, members: 3}
  ]

  @max_users 200
  @max_items 100

  def defaults do
    %{users: @users, channels: @channels, communities: @communities, groups: @groups}
  end

  def state_path do
    case Application.fetch_env(:a_elite_estrangeira, :whatsapp_state_path) do
      {:ok, path} ->
        path

      :error ->
        System.get_env("ELITE_WHATSAPP_STATE_PATH") ||
          Application.app_dir(:a_elite_estrangeira, ["priv", "local", "whatsapp-workspace.json"])
    end
  end

  def state, do: load_state(state_path())

  def load_state(nil), do: defaults()

  def load_state(path) when is_binary(path) do
    with {:ok, raw} <- File.read(path),
         {:ok, decoded} when is_map(decoded) <- Jason.decode(raw) do
      %{
        users: sanitize_users(Map.get(decoded, "users")),
        channels: sanitize_items(Map.get(decoded, "channels"), "channel"),
        communities: sanitize_items(Map.get(decoded, "communities"), "community"),
        groups: sanitize_items(Map.get(decoded, "groups"), "group")
      }
    else
      _ -> defaults()
    end
  end

  def save_state(state, path \\ state_path())

  def save_state(_state, nil), do: :ok

  def save_state(state, path) when is_map(state) and is_binary(path) do
    payload =
      Jason.encode!(%{
        users: sanitize_users(jsonable(state.users)),
        channels: sanitize_items(jsonable(state.channels), "channel"),
        communities: sanitize_items(jsonable(state.communities), "community"),
        groups: sanitize_items(jsonable(state.groups), "group")
      })

    tmp = path <> ".tmp-#{:erlang.unique_integer([:positive])}"

    with :ok <- File.mkdir_p(Path.dirname(path)),
         :ok <- File.write(tmp, payload),
         :ok <- File.rename(tmp, path) do
      :ok
    else
      {:error, reason} ->
        File.rm(tmp)
        {:error, reason}
    end
  end

  def users, do: state().users
  def channels, do: state().channels
  def communities, do: state().communities
  def groups, do: state().groups

  def overview do
    current = state()

    %{
      mode: "simulation",
      connected: false,
      storage: if(state_path(), do: "local_file", else: "memory"),
      users: current.users,
      channels: current.channels,
      communities: current.communities,
      groups: current.groups
    }
  end

  def toggle_automation(items, id) when is_list(items) do
    Enum.map(items, fn item ->
      if item.id == id, do: %{item | automation: not item.automation}, else: item
    end)
  end

  def add_user(users, name) when is_list(users) and is_binary(name) do
    name = name |> String.trim() |> String.slice(0, 120)

    cond do
      name == "" ->
        {:error, :empty_name}

      length(users) >= @max_users ->
        {:error, :too_many_users}

      true ->
        id = unique_user_id(users)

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

  def preview(detection \\ sample_detection(), users \\ nil, basis \\ :sample) do
    SiemDispatcher.simulate(detection, users || state().users, min_severity: "high", basis: basis)
  end

  defp unique_user_id(users) do
    taken = MapSet.new(users, & &1.id)
    next = length(users) + 1

    Stream.iterate(next, &(&1 + 1))
    |> Enum.find_value(fn n ->
      id = "user-sim-#{n}"
      if MapSet.member?(taken, id), do: nil, else: id
    end)
  end

  defp jsonable(items) when is_list(items) do
    Enum.map(items, fn item ->
      Map.new(item, fn {key, value} -> {to_string(key), value} end)
    end)
  end

  defp jsonable(_items), do: []

  defp sanitize_users(users) when is_list(users) do
    users
    |> Enum.take(@max_users)
    |> Enum.flat_map(fn
      %{"id" => id, "name" => name} = user when is_binary(id) and is_binary(name) ->
        if valid_id?(id) and String.trim(name) != "" do
          [
            %{
              id: id,
              name: name |> String.trim() |> String.slice(0, 120),
              role: pick(Map.get(user, "role"), ["owner", "analyst", "viewer"], "viewer"),
              status: pick(Map.get(user, "status"), ["active", "paused"], "active"),
              contact_hash: contact_hash(Map.get(user, "contact_hash"), id),
              message_count: count(Map.get(user, "message_count"))
            }
          ]
        else
          []
        end

      _user ->
        []
    end)
    |> Enum.uniq_by(& &1.id)
    |> nonempty_or(@users)
  end

  defp sanitize_users(_users), do: @users

  defp sanitize_items(items, kind) when is_list(items) do
    items
    |> Enum.take(@max_items)
    |> Enum.flat_map(fn
      %{"id" => id, "name" => name} = item when is_binary(id) and is_binary(name) ->
        if valid_id?(id) and String.trim(name) != "" do
          [
            %{
              id: id,
              name: name |> String.trim() |> String.slice(0, 120),
              kind: kind,
              automation: Map.get(item, "automation") == true,
              members: count(Map.get(item, "members"))
            }
          ]
        else
          []
        end

      _item ->
        []
    end)
    |> Enum.uniq_by(& &1.id)
    |> nonempty_or(default_items(kind))
  end

  defp sanitize_items(_items, kind), do: default_items(kind)

  defp default_items(kind) do
    case kind do
      "channel" -> @channels
      "community" -> @communities
      "group" -> @groups
    end
  end

  defp nonempty_or([], fallback), do: fallback
  defp nonempty_or(list, _fallback), do: list

  defp valid_id?(id), do: Regex.match?(~r/\A[A-Za-z0-9][A-Za-z0-9_-]{0,79}\z/, id)

  defp contact_hash(hash, id) when is_binary(hash) do
    if Regex.match?(~r/\Asim-[A-Za-z0-9_-]{1,80}\z/, hash), do: hash, else: "sim-#{id}"
  end

  defp contact_hash(_hash, id), do: "sim-#{id}"

  defp pick(value, allowed, fallback), do: if(value in allowed, do: value, else: fallback)

  defp count(value) when is_integer(value) and value >= 0, do: min(value, 1_000_000)
  defp count(_value), do: 0
end
