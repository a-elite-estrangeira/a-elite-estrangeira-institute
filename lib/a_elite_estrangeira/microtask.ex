defmodule AEliteEstrangeira.Microtask do
  @moduledoc false

  alias AEliteEstrangeira.AccessControl
  alias AEliteEstrangeira.Alerts
  alias AEliteEstrangeira.Backpressure
  alias AEliteEstrangeira.DatabaseBoot
  alias AEliteEstrangeira.FilesystemWatch
  alias AEliteEstrangeira.MissionTabs
  alias AEliteEstrangeira.SkeletonStore

  @catalog [
    %{
      action: "sense_skeleton",
      phase: "planning_and_direction",
      organ: "skeleton",
      known: "Skeleton declares hooks, goals, memory and hook state",
      to_discover: "Whether the skeleton is ready and what it currently declares",
      allowed: "read_only",
      budget_ms: 250
    },
    %{
      action: "collect_filesystem",
      phase: "collection",
      organ: "filesystem_watch",
      known: "Skeleton files are mapped by content hash on a declared cadence",
      to_discover: "How many files are watched and what changed since the last scan",
      allowed: "read_only",
      budget_ms: 250
    },
    %{
      action: "collect_database",
      phase: "collection",
      organ: "database",
      known: "The local database starts with the institute and guarantees its schema",
      to_discover: "Whether the database is ready, starting, failed or disabled",
      allowed: "read_only",
      budget_ms: 250
    },
    %{
      action: "process_pressure",
      phase: "processing",
      organ: "backpressure",
      known: "Load is absorbed by declared limits before it reaches the surfaces",
      to_discover: "Which operations are near their limit and what was shed",
      allowed: "read_only",
      budget_ms: 100
    },
    %{
      action: "analyze_security",
      phase: "analysis_and_production",
      organ: "access_control",
      known: "Copy, export, lock, pause and grant events are counted as they happen",
      to_discover: "What the security counters and alert state say right now",
      allowed: "read_only",
      budget_ms: 100
    },
    %{
      action: "disseminate_tabs",
      phase: "dissemination",
      organ: "mission_tabs",
      known: "One core holds at most four external tabs and one internal tab",
      to_discover: "Which tabs are open, how hops moved and where the dance phase is",
      allowed: "read_only",
      budget_ms: 100
    }
  ]

  def catalog, do: @catalog

  def actions, do: Enum.map(@catalog, & &1.action)

  def arm(action), do: Enum.find(@catalog, &(&1.action == action))

  def run(action) do
    case arm(action) do
      nil ->
        {:error, "microtask action not allowed"}

      arm ->
        started = System.monotonic_time(:millisecond)
        detail = sense(action)

        {:ok,
         %{
           action: action,
           ok: true,
           ms: System.monotonic_time(:millisecond) - started,
           phase: arm.phase,
           organ: arm.organ,
           detail: detail,
           predict: predict(action)
         }}
    end
  end

  def predict(action) do
    index = Enum.find_index(@catalog, &(&1.action == action))

    next =
      if index, do: Enum.at(@catalog, index + 1) || hd(@catalog), else: hd(@catalog)

    %{
      next_action: next.action,
      next_phase: next.phase,
      budget_ms: next.budget_ms,
      basis: "intelligence cycle order; budget declared, measured ms in each report"
    }
  end

  defp sense("sense_skeleton") do
    status = SkeletonStore.status()

    "skeleton #{status.state}: #{status.hooks} hook definitions, " <>
      "#{status.goals} goals, memory #{status.memory}, hook state #{status.hook_state}"
  end

  defp sense("collect_filesystem") do
    filesystem_detail(FilesystemWatch.status())
  end

  defp sense("collect_database") do
    status = DatabaseBoot.status()
    schema = status[:schema]

    "database #{status.state}: attempts #{status[:attempts] || 0}, " <>
      "schema #{inspect(schema)}"
  end

  defp sense("process_pressure") do
    status = Backpressure.status_all()
    operations = Map.delete(status, :now_ms)
    shed = operations |> Map.values() |> Enum.map(& &1.shed_count) |> Enum.sum()
    accepted = operations |> Map.values() |> Enum.map(& &1.accepted_count) |> Enum.sum()

    "pressure absorbed: #{map_size(operations)} operations tracked, " <>
      "#{accepted} accepted, #{shed} shed"
  end

  defp sense("analyze_security") do
    kpi = AccessControl.security_kpi()
    alerts = Alerts.status()
    total = kpi |> Map.values() |> Enum.sum()

    "security counters: #{total} events counted, " <>
      "alerts errors #{alerts.error_count}, denied #{alerts.denied_count}"
  end

  defp sense("disseminate_tabs") do
    snapshot = MissionTabs.snapshot()

    "mission tabs: #{length(snapshot.tabs)} open on one core " <>
      "(#{snapshot.external_count} external, #{snapshot.internal_count} internal, " <>
      "launched_on_boot #{snapshot.launched_on_boot}), " <>
      "#{length(snapshot.hops)} hops relayed, dance phase declared per tab"
  end

  def filesystem_detail(status) do
    changes = status[:changes] || %{}
    divergences = status[:divergences] || []
    hashes = status[:divergence_hashes] || %{}
    created = length(changes[:created] || [])
    changed = length(changes[:changed] || [])
    removed = length(changes[:removed] || [])

    base =
      "filesystem watch #{status.state}: #{status.watched} files watched, " <>
        "#{created} created, #{changed} changed, #{removed} removed, " <>
        "#{length(divergences)} divergences"

    case divergences do
      [] ->
        base

      _ ->
        named =
          divergences
          |> Enum.take(7)
          |> Enum.map_join(", ", fn path ->
            case hashes[path] do
              hash when is_binary(hash) and hash != "" -> "#{path}@#{hash}"
              _ -> path
            end
          end)

        more =
          if length(divergences) > 7,
            do: ", +#{length(divergences) - 7} more",
            else: ""

        base <> "; divergent files: " <> named <> more
    end
  end
end
