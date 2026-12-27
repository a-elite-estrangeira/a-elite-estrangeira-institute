defmodule AEliteEstrangeira.CareerFileExplorer do
  @moduledoc false

  alias AEliteEstrangeira.CareerResume

  @max_selected 8
  @max_pdf_bytes 2 * 1024 * 1024
  @max_entries 200

  def roots(opts \\ []) do
    home = System.user_home!()
    resume_dir = Keyword.get(opts, :resume_dir) || CareerResume.default_dir()

    [
      %{name: "Resumes", path: resume_dir},
      %{name: "Downloads", path: Path.join(home, "Downloads")},
      %{name: "Documents", path: Path.join(home, "Documents")},
      %{name: "Desktop", path: Path.join(home, "Desktop")}
    ]
    |> Enum.uniq_by(&normalize(&1.path))
  end

  def list(path \\ nil, opts \\ []) do
    roots = roots(opts)
    target = path || hd(roots).path

    with {:ok, canonical} <- canonical_within_roots(target, roots),
         {:ok, names} <- File.ls(canonical) do
      entries =
        names
        |> Enum.sort_by(&String.downcase/1)
        |> Enum.take(@max_entries)
        |> Enum.flat_map(&entry(canonical, &1))
        |> Enum.sort_by(fn entry -> {kind_order(entry.kind), String.downcase(entry.name)} end)

      {:ok,
       %{
         path: canonical,
         parent: parent_within_roots(canonical, roots),
         roots: roots,
         entries: entries,
         selected: selected(opts)
       }}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def select(path, opts \\ []) when is_binary(path) do
    with {:ok, canonical} <- canonical_within_roots(path, roots(opts)),
         :ok <- selectable_pdf(canonical) do
      current = selected_paths(opts)

      next =
        if canonical in current,
          do: current,
          else: Enum.take(current ++ [canonical], @max_selected)

      write_selection(next, opts)
      {:ok, %{selected: selected(opts)}}
    end
  end

  def clear_selection(opts \\ []) do
    write_selection([], opts)
    {:ok, %{selected: []}}
  end

  def selected(opts \\ []) do
    opts
    |> selected_paths()
    |> Enum.flat_map(fn path ->
      case entry(Path.dirname(path), Path.basename(path)) do
        [entry] -> [Map.put(entry, :selected, true)]
        [] -> []
      end
    end)
  end

  def selected_paths(opts \\ []) do
    case File.read(selection_path(opts)) do
      {:ok, content} ->
        case Jason.decode(content) do
          {:ok, paths} when is_list(paths) ->
            paths
            |> Enum.filter(&is_binary/1)
            |> Enum.filter(fn path ->
              match?({:ok, _}, canonical_within_roots(path, roots(opts))) and
                selectable_pdf(path) == :ok
            end)
            |> Enum.take(@max_selected)

          _ ->
            []
        end

      {:error, _reason} ->
        []
    end
  end

  defp entry(dir, name) do
    path = Path.join(dir, name)

    case File.stat(path) do
      {:ok, %File.Stat{type: :directory}} ->
        [%{name: name, path: path, kind: "folder", size: nil, selectable: false, selected: false}]

      {:ok, %File.Stat{type: :regular, size: size}} ->
        [
          %{
            name: name,
            path: path,
            kind: "file",
            size: size,
            selectable: selectable_pdf(path) == :ok,
            selected: false
          }
        ]

      _ ->
        []
    end
  end

  defp selectable_pdf(path) do
    cond do
      not String.ends_with?(String.downcase(path), ".pdf") ->
        {:error, :not_pdf}

      true ->
        case File.stat(path) do
          {:ok, %File.Stat{type: :regular, size: size}}
          when size > 0 and size < @max_pdf_bytes ->
            :ok

          {:ok, _stat} ->
            {:error, :pdf_size_out_of_range}

          {:error, reason} ->
            {:error, reason}
        end
    end
  end

  defp canonical_within_roots(path, roots) when is_binary(path) do
    canonical = path |> Path.expand() |> normalize()

    if Enum.any?(roots, fn root ->
         root_path = normalize(Path.expand(root.path))
         canonical == root_path or String.starts_with?(canonical, root_path <> "/")
       end) do
      {:ok, denormalize(canonical)}
    else
      {:error, :outside_roots}
    end
  end

  defp canonical_within_roots(_path, _roots), do: {:error, :invalid_path}

  defp parent_within_roots(path, roots) do
    parent = Path.dirname(path)

    case canonical_within_roots(parent, roots) do
      {:ok, canonical} -> if canonical == path, do: nil, else: canonical
      {:error, _reason} -> nil
    end
  end

  defp selection_path(opts) do
    resume_dir = Keyword.get(opts, :resume_dir) || CareerResume.default_dir()
    Path.join(resume_dir, "selected-resumes.json")
  end

  defp write_selection(paths, opts) do
    path = selection_path(opts)
    File.mkdir_p!(Path.dirname(path))
    tmp = path <> ".tmp"
    File.write!(tmp, Jason.encode!(paths))
    File.rename!(tmp, path)
    :ok
  end

  defp normalize(path), do: path |> String.replace("\\", "/") |> String.trim_trailing("/")

  defp denormalize(path) do
    if match?({:win32, _}, :os.type()), do: String.replace(path, "/", "\\"), else: path
  end

  defp kind_order("folder"), do: 0
  defp kind_order(_kind), do: 1
end
