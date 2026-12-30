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
    [_, frontmatter, body] = String.split(text, "---\n", parts: 3)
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
      timezone: schedule["timezone"],
      owner: get_in(fields, ["metadata", "owner"]),
      body: String.trim(body),
      file: Path.basename(path),
      name_matches: name_matches?(Path.basename(path), fields["id"], schedule)
    }
  end

  defp name_matches?(file, id, %{"kind" => "interval", "every" => every}),
    do: file == "#{id}__interval@#{every}.md"

  defp name_matches?(file, id, %{"kind" => "daily", "time" => time}),
    do: file == "#{id}__daily@#{time}.md"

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
