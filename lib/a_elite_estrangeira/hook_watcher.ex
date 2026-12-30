defmodule AEliteEstrangeira.HookWatcher do
  @moduledoc false

  use GenServer

  alias AEliteEstrangeira.FilesystemWatch

  @detectors %{
    "filesystem-divergence" => :filesystem_divergence,
    "usage" => :usage
  }

  def declarations(root) do
    root
    |> Path.join("hooks/definitions/watch/*.json")
    |> Path.wildcard()
    |> Enum.sort()
    |> Enum.flat_map(fn path ->
      with {:ok, body} <- File.read(path),
           {:ok, declaration} <- Jason.decode(body) do
        [Map.put(declaration, "path", path)]
      else
        _ -> []
      end
    end)
  end

  def poll(root, declaration, opts \\ []) do
    detector = Keyword.get(opts, :detector) || detector_fun(declaration["detector"])
    observed = detector.()
    state_file = Path.join([root, "hooks", "state", declaration["id"] <> ".json"])
    previous = read_state(state_file)
    dry_run = Keyword.get(opts, :dry_run, false)

    decision =
      cond do
        previous == nil -> {"silent", "first observation"}
        previous == observed -> {"silent", "unchanged"}
        true -> {"wake", "changed"}
      end

    unless dry_run do
      File.mkdir_p!(Path.dirname(state_file))
      File.write!(state_file, Jason.encode!(observed))
      append_log(root, declaration["id"], decision, observed, previous)
    end

    %{
      id: declaration["id"],
      decision: elem(decision, 0),
      reason: elem(decision, 1),
      observed: observed,
      previous: previous,
      dry_run: dry_run
    }
  end

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  @impl true
  def init(opts), do: {:ok, opts}

  @impl true
  def handle_info(:poll_enabled, state) do
    poll_enabled()
    {:noreply, state}
  end

  def poll_enabled do
    root = FilesystemWatch.find_root([])

    if root do
      root
      |> declarations()
      |> Enum.filter(& &1["enabled"])
      |> Enum.map(&poll(root, &1))
    else
      []
    end
  end

  def remove(root, id) do
    declaration = Path.join([root, "hooks", "definitions", "watch", id <> ".json"])
    archive_dir = Path.join([root, "hooks", "archive"])
    File.mkdir_p!(archive_dir)
    stamp = DateTime.utc_now() |> DateTime.to_iso8601() |> String.replace(":", "-")
    archived = Path.join(archive_dir, id <> "-" <> stamp <> ".json")

    case File.rename(declaration, archived) do
      :ok ->
        File.rm(Path.join([root, "hooks", "state", id <> ".json"]))
        File.rm(Path.join([root, "hooks", "logs", id <> ".jsonl"]))
        {:ok, archived}

      error ->
        error
    end
  end

  defp detector_fun(name) do
    case @detectors[name] do
      :filesystem_divergence ->
        fn ->
          status = FilesystemWatch.status()
          %{"divergences" => Enum.sort(status.divergences || [])}
        end

      :usage ->
        fn ->
          root = FilesystemWatch.find_root([])

          reading =
            root &&
              read_state(Path.join([root, "hooks", "state", "usage-reading.json"]))

          %{"latest" => (reading && reading["latest"]) || nil}
        end

      _ ->
        fn -> %{} end
    end
  end

  defp read_state(path) do
    with {:ok, body} <- File.read(path),
         {:ok, state} <- Jason.decode(body) do
      state
    else
      _ -> nil
    end
  end

  defp append_log(root, id, {decision, reason}, observed, previous) do
    log_file = Path.join([root, "hooks", "logs", id <> ".jsonl"])
    File.mkdir_p!(Path.dirname(log_file))

    entry = %{
      at: DateTime.utc_now() |> DateTime.to_iso8601(),
      decision: decision,
      reason: reason,
      observed: observed,
      previous: previous
    }

    File.write!(log_file, Jason.encode!(entry) <> "\n", [:append])
  end
end
