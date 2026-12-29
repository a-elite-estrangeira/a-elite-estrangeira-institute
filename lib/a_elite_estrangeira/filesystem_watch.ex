defmodule AEliteEstrangeira.FilesystemWatch do
  @moduledoc false

  use GenServer

  require Logger

  alias AEliteEstrangeira.OperatorCommand

  @content_schema "skeleton-v1"
  @map_rel "config/filesystem_watch_hashes.json"
  @initialized_rel "config/filesystem_watch_hashes.initialized"
  @root_files ~w(AGENTS.md SOUL.md IDENTITY.md USER.md MEMORY.md TOOLS.md HEARTBEAT.md)
  @watched_dirs ~w(memory workspace hooks subscriptions user dreams agents channels data docs)
  @config_files ~w(
    config/home.yaml
    config/skills.yaml
    config/workspace-state.json
    config/onboarding-starter-cards.json
    config/ideas-research-capabilities.json
  )
  @not_watched ~w(lib assets priv native tools schedules test _build deps target)
  @default_interval_ms 30_000
  @max_reported 200

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def status(server \\ __MODULE__) do
    GenServer.call(server, :status)
  catch
    :exit, _ -> %{state: "absent", watched: 0, changes: [], divergences: []}
  end

  def scan(server \\ __MODULE__) do
    GenServer.call(server, :scan, 30_000)
  catch
    :exit, _ -> %{state: "absent", watched: 0, changes: [], divergences: []}
  end

  def watched_paths(root) do
    root_files = Enum.filter(@root_files, &File.regular?(Path.join(root, &1)))
    config_files = Enum.filter(@config_files, &File.regular?(Path.join(root, &1)))

    dir_files =
      Enum.flat_map(@watched_dirs, fn dir ->
        root
        |> Path.join(dir)
        |> walk()
        |> Enum.map(&Path.relative_to(&1, root))
      end)

    (root_files ++ config_files ++ dir_files)
    |> Enum.reject(&(&1 in [@map_rel, @initialized_rel]))
    |> Enum.uniq()
    |> Enum.sort()
  end

  def hash_map(root) do
    Map.new(watched_paths(root), fn rel ->
      {rel, root |> Path.join(rel) |> File.read!() |> hash_content()}
    end)
  end

  def hash_content(content) when is_binary(content) do
    normalized = String.replace(content, "\r\n", "\n")
    :crypto.hash(:sha256, normalized) |> Base.encode16(case: :lower)
  end

  def diff(previous, current) when is_map(previous) and is_map(current) do
    created =
      for {path, _hash} <- current, not Map.has_key?(previous, path), do: path

    removed =
      for {path, _hash} <- previous, not Map.has_key?(current, path), do: path

    changed =
      for {path, hash} <- current,
          Map.has_key?(previous, path) and previous[path] != hash,
          do: path

    %{
      created: Enum.sort(created),
      changed: Enum.sort(changed),
      removed: Enum.sort(removed)
    }
  end

  def read_map(root) do
    path = Path.join(root, @map_rel)

    with {:ok, body} <- File.read(path),
         {:ok, %{"files" => files}} when is_map(files) <- Jason.decode(body) do
      {:ok, files}
    else
      _ -> :error
    end
  end

  def write_map(root, files) when is_map(files) do
    path = Path.join(root, @map_rel)
    File.mkdir_p!(Path.dirname(path))

    body =
      Jason.encode!(%{content_schema: @content_schema, files: files})

    tmp = path <> ".tmp"
    File.write!(tmp, body <> "\n")
    File.rename!(tmp, path)
    File.write!(Path.join(root, @initialized_rel), "1")
    :ok
  end

  def find_root(opts \\ []) do
    candidates =
      [Keyword.get(opts, :root), System.get_env("FILESYSTEM_WATCH_ROOT"), File.cwd!()] ++
        ancestors(File.cwd!()) ++ ancestors(priv_dir())

    Enum.find(candidates, fn dir ->
      dir && File.regular?(Path.join(dir, "AGENTS.md")) &&
        File.regular?(Path.join(dir, "MEMORY.md")) &&
        File.dir?(Path.join(dir, "workspace"))
    end)
  end

  @impl true
  def init(opts) do
    state = %{
      root: find_root(opts),
      interval_ms: Keyword.get(opts, :interval_ms, @default_interval_ms),
      runner: Keyword.get(opts, :runner, &OperatorCommand.run/3),
      record: Keyword.get(opts, :record, true),
      state: "starting",
      watched: 0,
      files: %{},
      changes: %{created: [], changed: [], removed: []},
      divergences: [],
      scans: 0,
      last_scan_at: nil,
      map_path: @map_rel,
      not_watched: @not_watched,
      error: nil
    }

    send(self(), :scan)
    {:ok, state}
  end

  @impl true
  def handle_call(:status, _from, state) do
    {:reply, public(state), state}
  end

  def handle_call(:scan, _from, state) do
    state = do_scan(state)
    {:reply, public(state), state}
  end

  @impl true
  def handle_info(:scan, state) do
    state = do_scan(state)
    if state.interval_ms, do: Process.send_after(self(), :scan, state.interval_ms)
    {:noreply, state}
  end

  defp do_scan(%{root: nil} = state) do
    %{state | state: "absent", error: "skeleton root not found"}
  end

  defp do_scan(state) do
    current = hash_map(state.root)

    previous =
      case read_map(state.root) do
        {:ok, files} -> files
        :error -> state.files
      end

    first? = previous == %{} and state.scans == 0

    changes =
      if first?, do: %{created: [], changed: [], removed: []}, else: diff(previous, current)

    divergences =
      (changes.created ++ changes.changed ++ changes.removed)
      |> Enum.sort()
      |> Enum.take(@max_reported)

    write_map(state.root, current)

    if divergences != [] and state.record do
      record_change(state, changes, map_size(current))
    end

    %{
      state
      | state: "watching",
        watched: map_size(current),
        files: current,
        changes: changes,
        divergences: divergences,
        scans: state.scans + 1,
        last_scan_at: DateTime.utc_now() |> DateTime.to_iso8601(),
        error: nil
    }
  rescue
    error ->
      Logger.warning("filesystem watch scan failed: #{Exception.message(error)}")
      %{state | state: "error", error: Exception.message(error)}
  end

  defp record_change(state, changes, watched) do
    payload = %{
      surface: "filesystem_watch",
      event_type: "skeleton_change",
      created: Enum.take(changes.created, @max_reported),
      changed: Enum.take(changes.changed, @max_reported),
      removed: Enum.take(changes.removed, @max_reported),
      watched: watched
    }

    runner = state.runner

    Task.start(fn ->
      case runner.("log_event", payload, 15_000) do
        {:ok, %{"ok" => true}} ->
          :ok

        other ->
          Logger.warning("filesystem watch log event not recorded: #{inspect(other)}")
      end
    end)

    :ok
  end

  defp public(state) do
    %{
      state: state.state,
      watched: state.watched,
      changes: state.changes,
      divergences: state.divergences,
      divergence_hashes:
        Map.new(state.divergences, fn path ->
          {path, state.files |> Map.get(path, "") |> String.slice(0, 12)}
        end),
      scans: state.scans,
      last_scan_at: state.last_scan_at,
      map_path: state.map_path,
      content_schema: @content_schema,
      not_watched: state.not_watched,
      error: state.error
    }
  end

  defp walk(dir) do
    case File.ls(dir) do
      {:ok, entries} ->
        Enum.flat_map(entries, fn entry ->
          path = Path.join(dir, entry)

          cond do
            File.dir?(path) -> walk(path)
            File.regular?(path) -> [path]
            true -> []
          end
        end)

      _ ->
        []
    end
  end

  defp ancestors(dir) do
    dir
    |> Stream.iterate(&Path.dirname/1)
    |> Enum.take(9)
    |> Enum.uniq()
  end

  defp priv_dir do
    :a_elite_estrangeira |> :code.priv_dir() |> to_string()
  rescue
    _ -> File.cwd!()
  end
end
