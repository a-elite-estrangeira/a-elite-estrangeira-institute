defmodule AEliteEstrangeira.CronDeclarations do
  @buckets ~w(secondly minutely hourly daily weekly monthly yearly runonce)

  def list(root) do
    for dir <- ["cron.d", "system-cron.d"],
        bucket <- @buckets,
        path <- Path.wildcard(Path.join(root, "workspace/#{dir}/#{bucket}/*.md")) do
      path |> parse_file(bucket) |> Map.put(:dir, dir)
    end
    |> Enum.sort_by(& &1.id)
  end

  def parse_file(path, bucket) do
    text = path |> File.read!() |> String.replace("\r\n", "\n")

    case String.split(text, "---\n", parts: 3) do
      [_, frontmatter, body] -> parse_parts(path, bucket, frontmatter, body)
      _ -> invalid(path, bucket, "missing frontmatter")
    end
  rescue
    error -> invalid(path, bucket, Exception.message(error))
  end

  defp invalid(path, bucket, reason) do
    %{
      id: Path.basename(path, ".md"),
      enabled: false,
      mode: nil,
      bucket: bucket,
      kind: nil,
      every: nil,
      time: nil,
      at: nil,
      timezone: nil,
      owner: nil,
      body: "",
      file: Path.basename(path),
      path: path,
      name_matches: false,
      valid: false,
      invalid_reason: reason
    }
  end

  defp parse_parts(path, bucket, frontmatter, body) do
    fields = parse_fields(frontmatter)
    schedule = Map.get(fields, "schedule", %{})

    %{
      id: fields["id"],
      enabled: fields["enabled"] == "true",
      mode: fields["mode"],
      bucket: bucket,
      kind: schedule["kind"],
      every: schedule["every"],
      time: schedule["time"],
      at: schedule["at"],
      timezone: schedule["timezone"],
      owner: get_in(fields, ["metadata", "owner"]),
      body: String.trim(body),
      file: Path.basename(path),
      path: path,
      name_matches: name_matches?(Path.basename(path), fields["id"], schedule),
      valid: fields["id"] != nil and schedule["kind"] != nil,
      invalid_reason: nil
    }
  end

  def archive(root, dir, path) do
    archive_dir = Path.join(root, "workspace/#{dir}/_archive")
    File.mkdir_p!(archive_dir)
    target = Path.join(archive_dir, Path.basename(path))

    case File.rename(path, target) do
      :ok -> {:ok, target}
      error -> error
    end
  end

  def remove(root, dir, path), do: archive(root, dir, path)

  def quarantine(root, dir, path) do
    invalid_dir = Path.join(root, "workspace/#{dir}/_invalid")
    File.mkdir_p!(invalid_dir)
    target = Path.join(invalid_dir, Path.basename(path))

    case File.rename(path, target) do
      :ok -> {:ok, target}
      error -> error
    end
  end

  defp name_matches?(file, id, %{"kind" => "interval", "every" => every}),
    do: file == "#{id}__interval@#{every}.md"

  defp name_matches?(file, id, %{"kind" => "daily", "time" => time}),
    do: file == "#{id}__daily@#{time}.md"

  defp name_matches?(file, id, %{"kind" => "runonce", "at" => at}),
    do: file == "#{id}__runonce@#{at}.md"

  defp name_matches?(_file, _id, _schedule), do: false

  defp parse_fields(frontmatter) do
    {fields, _section} =
      frontmatter
      |> String.split("\n", trim: true)
      |> Enum.reduce({%{}, nil}, fn line, {fields, section} ->
        cond do
          String.starts_with?(line, "  ") ->
            [key, value] = split_pair(String.trim(line))
            {put_in(fields, [section, key], value), section}

          String.ends_with?(line, ":") ->
            key = String.trim_trailing(line, ":")
            {Map.put(fields, key, %{}), key}

          true ->
            [key, value] = split_pair(line)
            {Map.put(fields, key, value), nil}
        end
      end)

    fields
  end

  defp split_pair(line) do
    [key, value] = String.split(line, ": ", parts: 2)
    [key, String.trim(value)]
  end
end
