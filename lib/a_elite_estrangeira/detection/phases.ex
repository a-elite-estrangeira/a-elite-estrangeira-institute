defmodule AEliteEstrangeira.Detection.Phases do
  @moduledoc false

  @skip_reasons %{
    large: "file(s) over the size limit were not collected; split or move them and scan again",
    deadline: "file(s) were not collected before the scan deadline; scan a smaller folder",
    unreadable: "file(s) could not be read; fix access and scan again",
    unreadable_dirs: "folder(s) could not be opened; fix access and scan again",
    truncated_files:
      "the file limit was reached and the rest was not collected; scan a smaller folder",
    truncated_depth: "folder(s) past the depth limit were not collected; scan them directly",
    skipped_links:
      "link(s) were not followed and their target was not collected; scan the target directly",
    invalid: "collected record(s) failed normalization and were dropped; scan again"
  }

  def planning do
    %{
      known: [
        "Known: only the folder selected for this scan is examined.",
        "Known: classification uses file names only; file contents are not inspected."
      ],
      seeking: [
        "Seeking: .log and .txt files whose names match the ten detection types.",
        "Seeking: file and line counts per type, with severity, SLA and action per type."
      ],
      limits: [
        "Limits: files over the size limit, past the depth limit or past the file limit are not collected and are counted as gaps.",
        "Limits: a report or dispatch is produced only from a complete collection with verified analysis."
      ]
    }
  end

  def planning_lines do
    plan = planning()
    plan.known ++ plan.seeking ++ plan.limits
  end

  def collection(collected, skipped) when is_integer(collected) and is_map(skipped) do
    skipped =
      Map.new(@skip_reasons, fn {reason, _text} ->
        {reason, skipped |> Map.get(reason, 0) |> count()}
      end)

    gaps =
      for {reason, text} <- @skip_reasons,
          Map.fetch!(skipped, reason) > 0,
          do: "#{Map.fetch!(skipped, reason)} #{text}."

    %{
      complete: gaps == [],
      collected: count(collected),
      skipped: skipped,
      skipped_total: skipped |> Map.values() |> Enum.sum(),
      gaps: gaps
    }
  end

  def process_init do
    %{kept: [], seen: MapSet.new(), input: 0, duplicates: 0, invalid: 0}
  end

  def process_add(acc, file) when is_map(acc) do
    acc = %{acc | input: acc.input + 1}

    case normalize_file(file) do
      {:ok, normalized} ->
        if MapSet.member?(acc.seen, normalized.normalized_path) do
          %{acc | duplicates: acc.duplicates + 1}
        else
          %{
            acc
            | kept: [normalized | acc.kept],
              seen: MapSet.put(acc.seen, normalized.normalized_path)
          }
        end

      :error ->
        %{acc | invalid: acc.invalid + 1}
    end
  end

  def process_finalize(acc) when is_map(acc) do
    %{
      files: acc.kept |> Enum.reverse() |> Enum.sort_by(& &1.path),
      input: acc.input,
      duplicates: acc.duplicates,
      invalid: acc.invalid
    }
  end

  def process_files(files) when is_list(files) do
    files
    |> Enum.reduce(process_init(), &process_add(&2, &1))
    |> process_finalize()
  end

  def verify_analysis(processed_files, detection, analytics)
      when is_list(processed_files) and is_list(detection) do
    expected =
      Enum.reduce(processed_files, %{}, fn file, acc ->
        Map.update(acc, file.type, %{files: 1, lines: file.lines}, fn total ->
          %{files: total.files + 1, lines: total.lines + file.lines}
        end)
      end)

    actual =
      Enum.reduce(detection, %{}, fn row, acc ->
        type = Map.get(row, :type)
        entry = %{files: count(Map.get(row, :files)), lines: count(Map.get(row, :lines))}

        Map.update(acc, type, entry, fn total ->
          %{files: total.files + entry.files, lines: total.lines + entry.lines}
        end)
      end)

    mismatches =
      []
      |> add_mismatch(expected != actual, "detection totals do not match the processed files")
      |> add_mismatch(
        length(detection) != map_size(actual),
        "detection contains a repeated type"
      )
      |> add_mismatch(not is_map(analytics), "analytics are missing")
      |> add_mismatch(
        is_map(analytics) and Map.get(analytics, :types) != length(detection),
        "analytics type count does not match the detection"
      )
      |> add_mismatch(
        is_map(analytics) and
          Map.get(analytics, :critical_types) !=
            Enum.count(detection, &(Map.get(&1, :severity) == "critical")),
        "analytics critical count does not match the detection"
      )

    %{verified: mismatches == [], mismatches: mismatches}
  end

  def gate(integrity, verification) do
    reasons =
      []
      |> add_reasons(integrity_reasons(integrity))
      |> add_reasons(verification_reasons(verification))

    if reasons == [], do: :ok, else: {:error, reasons}
  end

  def assessment(context) when is_map(context) do
    complete = Map.get(context, :complete) == true
    verified = Map.get(context, :verified) == true
    subject = Map.get(context, :subject, "the listed types are present in the collected material")
    timeframe = Map.get(context, :timeframe, "at the time of this scan")
    known = Map.get(context, :known, [])
    unknown = Map.get(context, :unknown, [])
    gaps = Map.get(context, :gaps, [])

    {term, range, confidence} =
      if complete and verified do
        {"probable", "75%, give or take about 12%", "moderate"}
      else
        {"chances about even", "50%, give or take about 10%", "low"}
      end

    basis =
      cond do
        complete and verified ->
          "the collection is complete and the analysis totals were rechecked; classification is by file name and contents were not inspected"

        complete ->
          "the collection is complete, but the analysis was not verified against the processed material"

        verified ->
          "the analysis totals were rechecked, but the collection is incomplete"

        true ->
          "the collection is incomplete or unproven and the analysis was not verified against the processed material"
      end

    judgment = "Judgment: it is #{term} (#{range}) that #{subject} #{timeframe}."

    lines =
      Enum.map(known, &"Known: #{&1}") ++
        Enum.map(unknown, &"Unknown: #{&1}") ++
        ["Not impacted: not assessed by this scan."] ++
        [judgment] ++
        ["Confidence: #{confidence}, because #{basis}."] ++
        Enum.map(gaps, &"Gap: #{&1}") ++
        [
          "What would change this judgment: inspecting file contents, or a new complete collection with verified analysis."
        ]

    %{
      term: term,
      range: range,
      confidence: confidence,
      confidence_basis: basis,
      judgment: judgment,
      known: known,
      unknown: unknown,
      gaps: gaps,
      lines: lines
    }
  end

  def scan_assessment(detection, integrity, verification, basis \\ :scan) do
    files = Enum.sum(Enum.map(detection, &count(Map.get(&1, :files))))
    lines = Enum.sum(Enum.map(detection, &count(Map.get(&1, :lines))))

    known =
      if detection == [] do
        [
          "searched .log and .txt file names for the ten detection types and no type matched.",
          "0 file(s) and 0 line(s) are listed."
        ]
      else
        ["#{length(detection)} type(s), #{files} file(s) and #{lines} line(s) are listed."]
      end

    unknown =
      ["file contents were not inspected; classification is by file name only."] ++
        basis_unknown(basis)

    gaps =
      integrity_gaps(integrity) ++
        verification_reasons(verification) ++ basis_gaps(basis)

    assessment(%{
      complete: is_map(integrity) and Map.get(integrity, :complete) == true,
      verified: is_map(verification) and Map.get(verification, :verified) == true,
      subject:
        if(detection == [],
          do: "no listed type is present in the collected material",
          else: "the listed types are present in the collected material"
        ),
      timeframe:
        if(basis == :scan, do: "at the time of this scan", else: "at the time of this preview"),
      known: known,
      unknown: unknown,
      gaps: gaps
    })
  end

  defp basis_unknown(:scan), do: []
  defp basis_unknown(:sample), do: ["the listed rows are a sample, not a collection."]

  defp basis_unknown(_basis),
    do: ["the listed rows were supplied as input and were not checked against a collection."]

  defp basis_gaps(:scan), do: []

  defp basis_gaps(_basis),
    do: ["run a scan and use its verified detection before treating this as a finding."]

  defp integrity_gaps(integrity) when is_map(integrity), do: Map.get(integrity, :gaps, [])
  defp integrity_gaps(_integrity), do: ["collection integrity was not supplied."]

  defp integrity_reasons(integrity) when is_map(integrity) do
    if Map.get(integrity, :complete) == true, do: [], else: integrity_gaps(integrity)
  end

  defp integrity_reasons(_integrity), do: ["collection integrity was not supplied."]

  defp verification_reasons(verification) when is_map(verification) do
    if Map.get(verification, :verified) == true,
      do: [],
      else: Map.get(verification, :mismatches, ["analysis was not verified."])
  end

  defp verification_reasons(_verification), do: ["analysis was not verified."]

  defp normalize_file(file) when is_map(file) do
    path = Map.get(file, :path)
    lines = Map.get(file, :lines)
    size = Map.get(file, :size)

    if is_binary(path) and String.trim(path) != "" and is_integer(lines) and lines >= 0 and
         is_integer(size) and size >= 0 do
      normalized_path =
        path |> String.replace("\\", "/") |> String.trim() |> String.downcase()

      {:ok,
       file
       |> Map.put(:path, path |> String.replace("\\", "/") |> String.trim())
       |> Map.put(:name, Map.get(file, :name) || Path.basename(normalized_path))
       |> Map.put(:normalized_path, normalized_path)
       |> Map.put(:type, classify(normalized_path))}
    else
      :error
    end
  end

  defp normalize_file(_file), do: :error

  defp classify(path) do
    cond do
      String.contains?(path, "cookie") -> "Cookies"
      String.contains?(path, "password") -> "Passwords"
      String.contains?(path, "autofill") -> "Autofill"
      String.contains?(path, "information") -> "Information"
      String.contains?(path, "domain") -> "Domain detect"
      String.contains?(path, "google") -> "Google accounts"
      String.contains?(path, "notice") -> "Notice"
      String.contains?(path, "history") -> "History"
      String.contains?(path, "login") -> "Logins"
      true -> "Other log"
    end
  end

  defp add_mismatch(mismatches, true, text), do: mismatches ++ [text]
  defp add_mismatch(mismatches, false, _text), do: mismatches

  defp add_reasons(reasons, more), do: reasons ++ more

  defp count(value) when is_integer(value) and value > 0, do: value
  defp count(_value), do: 0
end
