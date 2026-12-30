defmodule AEliteEstrangeira.SkeletonStore do
  @moduledoc false

  alias AEliteEstrangeira.{FilesystemWatch, Training}

  @sections ~w(Facts Preferences Commitments)
  @max_text 500
  @max_objective 300
  @max_events 20
  @hook_families ~w(surface microtask game magic)
  @secret_pattern ~r/(password|passwd|token|cookie|secret|api[_-]?key|private[_-]?key)\s*[:=]/i

  def root(opts \\ []), do: FilesystemWatch.find_root(opts)

  def status(opts \\ []) do
    case root(opts) do
      nil ->
        %{state: "absent", hooks: 0, goals: 0, memory: false}

      root ->
        %{
          state: "ready",
          hooks: length(list_hooks(root)),
          goals: length(list_goals(root)),
          memory: File.regular?(Path.join(root, "MEMORY.md")),
          hook_state: read_hook_state(root) != nil
        }
    end
  end

  def append_memory(section, text, opts \\ [])

  def append_memory(section, text, opts)
      when section in @sections and is_binary(text) do
    with {:ok, root} <- require_root(opts),
         :ok <- validate_text(text) do
      line = "- " <> String.trim(text)
      path = Path.join(root, "MEMORY.md")
      body = File.read!(path)

      if String.contains?(body, line) do
        {:ok, %{section: section, added: false}}
      else
        File.write!(path, insert_under_section(body, section, line))
        append_daily_log(root, "Memory updated under #{section}.")
        {:ok, %{section: section, added: true}}
      end
    end
  end

  def append_memory(_section, _text, _opts), do: {:error, "unknown section"}

  def list_hooks(root) do
    root
    |> Path.join("hooks/definitions")
    |> json_files()
    |> Enum.flat_map(fn path ->
      case path |> File.read!() |> Jason.decode() do
        {:ok, %{"objective" => objective} = event} when is_binary(objective) ->
          [Map.merge(event, hook_identity(root, path))]

        _ ->
          []
      end
    end)
    |> Enum.take(@max_events)
  end

  def save_hook(event, opts \\ [])

  def save_hook(%{"objective" => objective} = event, opts)
      when is_binary(objective) do
    with {:ok, root} <- require_root(opts),
         :ok <- validate_text(objective, @max_objective) do
      entry =
        %{
          "name" => hook_name(event, objective),
          "family" => hook_family(event),
          "objective" => String.trim(objective),
          "known" => text_field(event, "known"),
          "toDiscover" => text_field(event, "toDiscover"),
          "marker" => text_field(event, "marker", "[CONTINUE]"),
          "maxCycles" => cycles_field(event),
          "surface" => surface_field(event)
        }
        |> Map.merge(Map.take(event, ~w(species level minLevel rubric training strategy)))
        |> Training.enrich(heartbeat_metrics(root))

      dir = Path.join([root, "hooks", "definitions", entry["family"]])
      File.mkdir_p!(dir)
      path = Path.join(dir, entry["name"] <> ".json")
      atomic_write(path, Jason.encode!(entry) <> "\n")
      {:ok, entry}
    end
  end

  def save_hook(_event, _opts), do: {:error, "objective required"}

  def delete_hook(objective, opts \\ []) when is_binary(objective) do
    with {:ok, root} <- require_root(opts) do
      path =
        root
        |> Path.join("hooks/definitions")
        |> json_files()
        |> Enum.find(fn candidate ->
          case candidate |> File.read!() |> Jason.decode() do
            {:ok, %{"objective" => ^objective}} -> true
            _ -> false
          end
        end)

      removed = not is_nil(path) and File.rm(path) == :ok
      {:ok, %{removed: removed}}
    end
  end

  def save_hook_state(state, opts \\ []) when is_map(state) or is_nil(state) do
    with {:ok, root} <- require_root(opts) do
      dir = Path.join(root, "hooks/state")
      File.mkdir_p!(dir)
      path = Path.join(dir, "mission-event-live.json")

      if state in [nil, %{}] do
        File.rm(path)
        {:ok, %{saved: false}}
      else
        atomic_write(path, Jason.encode!(state) <> "\n")
        {:ok, %{saved: true}}
      end
    end
  end

  def read_hook_state(root) do
    path = Path.join([root, "hooks", "state", "mission-event-live.json"])

    with {:ok, body} <- File.read(path),
         {:ok, state} when is_map(state) <- Jason.decode(body) do
      state
    else
      _ -> nil
    end
  end

  def list_goals(root) do
    case File.ls(Path.join(root, "workspace/goals")) do
      {:ok, entries} ->
        Enum.filter(entries, &File.dir?(Path.join([root, "workspace", "goals", &1])))

      _ ->
        []
    end
  end

  def create_goal(title, description, opts \\ [])
      when is_binary(title) and is_binary(description) do
    with {:ok, root} <- require_root(opts),
         :ok <- validate_text(title, 120),
         :ok <- validate_text(description) do
      slug = slug(title)
      base = Path.join([root, "workspace", "goals", slug])

      if File.dir?(base) do
        {:ok, %{slug: slug, created: false}}
      else
        Enum.each(~w(files hidden_files briefs crons references), fn sub ->
          dir = Path.join(base, sub)
          File.mkdir_p!(dir)
          File.write!(Path.join(dir, ".gitkeep"), "")
        end)

        File.write!(
          Path.join(base, "GOAL.md"),
          "# #{String.trim(title)}\n\n#{String.trim(description)}\n\n## Status\n\nActive.\n"
        )

        append_daily_log(root, "Goal created: #{slug}.")
        {:ok, %{slug: slug, created: true}}
      end
    end
  end

  def slug(text) do
    text
    |> String.downcase()
    |> String.replace(~r/[^a-z0-9]+/, "-")
    |> String.trim("-")
    |> String.slice(0, 80)
    |> case do
      "" -> "item"
      slug -> slug
    end
  end

  defp require_root(opts) do
    case root(opts) do
      nil -> {:error, "skeleton root not found"}
      root -> {:ok, root}
    end
  end

  defp validate_text(text, max \\ @max_text) do
    trimmed = String.trim(text)

    cond do
      trimmed == "" -> {:error, "text required"}
      String.length(trimmed) > max -> {:error, "text too long"}
      Regex.match?(@secret_pattern, trimmed) -> {:error, "secret-like text refused"}
      true -> :ok
    end
  end

  defp insert_under_section(body, section, line) do
    heading = "## #{section}"

    if String.contains?(body, heading) do
      String.replace(body, heading <> "\n", heading <> "\n\n" <> line <> "\n", global: false)
    else
      String.trim_trailing(body) <> "\n\n" <> heading <> "\n\n" <> line <> "\n"
    end
  end

  defp append_daily_log(root, entry) do
    date = Date.utc_today() |> Date.to_iso8601()
    dir = Path.join(root, "memory/log")
    File.mkdir_p!(dir)
    path = Path.join(dir, date <> ".md")

    unless File.exists?(path), do: File.write!(path, "# #{date}\n\n")
    File.write!(path, "- #{entry}\n", [:append])
    :ok
  end

  defp hook_identity(root, path) do
    relative =
      path
      |> Path.relative_to(Path.join(root, "hooks/definitions"))
      |> Path.split()

    case relative do
      [family, file] when family in @hook_families ->
        %{"name" => Path.rootname(file), "family" => family}

      [file] ->
        %{"name" => Path.rootname(file), "family" => "surface"}

      _ ->
        %{}
    end
  end

  defp hook_name(event, objective) do
    case event["name"] do
      name when is_binary(name) ->
        if slug(name) == name and String.length(name) <= 40,
          do: name,
          else: short_slug(objective)

      _ ->
        short_slug(objective)
    end
  end

  defp short_slug(objective) do
    objective
    |> String.split(":", parts: 2)
    |> hd()
    |> slug()
    |> String.slice(0, 40)
    |> String.trim("-")
    |> case do
      "" -> "item"
      name -> name
    end
  end

  defp hook_family(event) do
    if event["family"] in @hook_families, do: event["family"], else: "surface"
  end

  defp json_files(dir) do
    case File.ls(dir) do
      {:ok, entries} ->
        entries
        |> Enum.sort()
        |> Enum.flat_map(fn entry ->
          path = Path.join(dir, entry)

          cond do
            File.dir?(path) -> json_files(path)
            String.ends_with?(entry, ".json") -> [path]
            true -> []
          end
        end)

      _ ->
        []
    end
  end

  defp text_field(event, key, default \\ "") do
    case Map.get(event, key) do
      value when is_binary(value) -> String.slice(value, 0, @max_text)
      _ -> default
    end
  end

  defp cycles_field(event) do
    case Map.get(event, "maxCycles") do
      value when is_integer(value) and value > 0 and value <= 100 -> value
      _ -> 4
    end
  end

  defp surface_field(event) do
    case Map.get(event, "surface") do
      value when is_list(value) -> Enum.take(value, 50)
      _ -> nil
    end
  end

  defp atomic_write(path, body) do
    tmp = path <> ".tmp"
    File.write!(tmp, body)
    File.rename!(tmp, path)
    :ok
  end

  defp heartbeat_metrics(root) do
    path = Path.join(root, "hooks/state/mission-heartbeat.json")

    with {:ok, body} <- File.read(path),
         {:ok, %{"metrics" => metrics}} <- Jason.decode(body) do
      metrics
    else
      _ -> nil
    end
  end
end
