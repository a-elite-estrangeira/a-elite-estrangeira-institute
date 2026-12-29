defmodule AEliteEstrangeira.CodeImprovement do
  @moduledoc false

  @families ["format", "nil_comparison", "empty_string_length", "text_hygiene"]

  def families, do: @families

  def run(root, path) when is_binary(root) and is_map(path) do
    started = System.monotonic_time(:millisecond)
    station = path[:specialization_station] || path["specialization_station"] || 1
    order = rotate(@families, rem(station - 1, length(@families)))

    result =
      Enum.find_value(order, fn family ->
        case apply_family(root, family, station) do
          %{changed: true} = report -> report
          _ -> nil
        end
      end) ||
        %{
          changed: false,
          family: nil,
          file: nil,
          replacements: 0,
          detail: "no small-batch debt found in this rotation; declared clean"
        }

    Map.merge(result, %{
      station: station,
      path: path[:path] || path["path"],
      ms: System.monotonic_time(:millisecond) - started,
      verify:
        if(result.changed, do: "parse_ok; focused test owed before publish", else: "scan_only"),
      rollback: "original restored if verification fails"
    })
  rescue
    error ->
      %{
        changed: false,
        family: nil,
        file: nil,
        replacements: 0,
        station: path[:specialization_station],
        path: path[:path],
        ms: 0,
        verify: "failed",
        rollback: "no change kept",
        detail: "improvement failed and kept nothing: #{Exception.message(error)}"
      }
  end

  defp rotate(list, 0), do: list
  defp rotate(list, n), do: Enum.drop(list, n) ++ Enum.take(list, n)

  defp files(root, patterns) do
    patterns
    |> Enum.flat_map(&Path.wildcard(Path.join(root, &1)))
    |> Enum.sort()
  end

  defp apply_family(root, "format", station) do
    root
    |> files(["lib/**/*.ex", "test/**/*.exs"])
    |> rotate_files(station)
    |> Enum.find_value(fn file ->
      original = File.read!(file)
      formatted = original |> Code.format_string!() |> IO.iodata_to_binary()
      formatted = if String.ends_with?(formatted, "\n"), do: formatted, else: formatted <> "\n"
      if formatted != original, do: write_verified(root, file, original, formatted, "format", 1)
    end)
  end

  defp apply_family(root, "nil_comparison", station) do
    transform(root, station, "nil_comparison", fn content ->
      Regex.replace(~r/\b([a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)*) != nil\b/, content, fn _,
                                                                                          expr ->
        "not is_nil(#{expr})"
      end)
    end)
  end

  defp apply_family(root, "empty_string_length", station) do
    transform(root, station, "empty_string_length", fn content ->
      Regex.replace(
        ~r/String\.length\(([a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)*)\) > 0\b/,
        content,
        fn _, expr -> ~s(#{expr} != "") end
      )
    end)
  end

  defp apply_family(root, "text_hygiene", station) do
    root
    |> files(["lib/**/*.ex", "test/**/*.exs", "docs/**/*.md", "*.md"])
    |> rotate_files(station)
    |> Enum.find_value(fn file ->
      original = File.read!(file)

      cleaned =
        original
        |> String.replace(~r/[ \t]+(\r?\n)/, "\\1")
        |> ensure_final_newline()

      if cleaned != original,
        do: write_verified(root, file, original, cleaned, "text_hygiene", 1)
    end)
  end

  defp transform(root, station, family, fun) do
    root
    |> files(["lib/**/*.ex"])
    |> rotate_files(station)
    |> Enum.find_value(fn file ->
      original = File.read!(file)
      changed = fun.(original)

      if changed != original do
        replacements =
          length(String.split(changed, "not is_nil(")) +
            length(String.split(changed, ~s( != ""))) -
            length(String.split(original, "not is_nil(")) -
            length(String.split(original, ~s( != "")))

        write_verified(root, file, original, changed, family, max(replacements, 1))
      end
    end)
  end

  defp rotate_files([], _station), do: []

  defp rotate_files(files, station) do
    rotate(files, rem(station - 1, length(files)))
  end

  defp ensure_final_newline(""), do: ""

  defp ensure_final_newline(content),
    do: if(String.ends_with?(content, "\n"), do: content, else: content <> "\n")

  defp write_verified(root, file, original, changed, family, replacements) do
    with {:ok, _quoted} <- Code.string_to_quoted(changed),
         :ok <- atomic_write(file, changed),
         {:ok, _quoted} <- file |> File.read!() |> Code.string_to_quoted() do
      %{
        changed: true,
        family: family,
        file: Path.relative_to(file, root),
        replacements: replacements,
        bytes_before: byte_size(original),
        bytes_after: byte_size(changed),
        detail:
          "#{family} improved #{Path.relative_to(file, root)} in one small batch " <>
            "(#{replacements} replacement(s), #{byte_size(original)} to #{byte_size(changed)} bytes)"
      }
    else
      _ ->
        atomic_write(file, original)

        %{
          changed: false,
          family: family,
          file: Path.relative_to(file, root),
          replacements: 0,
          detail: "#{family} verification failed; original restored"
        }
    end
  end

  defp atomic_write(file, content) do
    tmp = file <> ".improvement-tmp"
    File.write!(tmp, content)
    File.rename!(tmp, file)
  end
end
