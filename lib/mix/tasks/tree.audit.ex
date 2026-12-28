defmodule Mix.Tasks.Tree.Audit do
  @moduledoc false

  @shortdoc "Audits the project tree for residue and divergence"

  use Mix.Task

  @skip ~w(_build deps target browser-data .git node_modules __pycache__)

  @impl Mix.Task
  def run(_args) do
    root = File.cwd!()
    files = walk(root, root)

    checks = [
      {"residue", residue(files)},
      {"duplicated_names", duplicated(files)},
      {"comments", comments(root, files)}
    ]

    Enum.each(checks, fn {name, items} ->
      Mix.shell().info("#{name}: #{length(items)}")
      Enum.each(items, &Mix.shell().info("  #{&1}"))
    end)

    total = checks |> Enum.map(fn {_, items} -> length(items) end) |> Enum.sum()
    if total > 0, do: Mix.raise("tree.audit: #{total} finding(s)")
    Mix.shell().info("tree.audit: clean")
  end

  defp walk(dir, root) do
    case File.ls(dir) do
      {:ok, entries} ->
        Enum.flat_map(entries, fn entry ->
          path = Path.join(dir, entry)

          cond do
            entry in @skip -> []
            File.dir?(path) -> walk(path, root)
            true -> [Path.relative_to(path, root)]
          end
        end)

      _ ->
        []
    end
  end

  defp residue(files) do
    Enum.filter(files, &(String.ends_with?(&1, ".pyc") or String.ends_with?(&1, ".orig")))
  end

  defp duplicated(files) do
    files
    |> Enum.group_by(&Path.basename/1)
    |> Enum.filter(fn {_name, paths} -> length(paths) > 1 end)
    |> Enum.flat_map(fn {name, paths} -> ["#{name}: #{Enum.join(paths, ", ")}"] end)
  end

  defp comments(root, files) do
    files
    |> Enum.filter(&String.ends_with?(&1, [".ex", ".exs", ".rs"]))
    |> Enum.flat_map(fn file ->
      case File.read(Path.join(root, file)) do
        {:ok, text} ->
          text
          |> String.split("\n")
          |> Enum.with_index(1)
          |> Enum.filter(fn {line, _} ->
            Regex.match?(~r/^\s*(#|\/\/)\s+\S/, line) and not String.contains?(line, "#!")
          end)
          |> Enum.map(fn {_line, n} -> "#{file}:#{n}" end)

        _ ->
          []
      end
    end)
  end
end
