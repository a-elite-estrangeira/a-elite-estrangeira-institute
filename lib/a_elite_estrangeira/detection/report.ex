defmodule AEliteEstrangeira.Detection.Report do
  @moduledoc false

  @max_rows 200

  def html(detection, analytics \\ nil, opts \\ []) when is_list(detection) do
    assessment = assessment(detection, opts)
    rows =
      detection
      |> Enum.take(@max_rows)
      |> Enum.map_join("\n", fn row ->
        "<tr><td>#{esc(row.type)}</td><td>#{esc(row.severity)}</td><td>#{row.files}</td>" <>
          "<td>#{row.lines}</td><td>#{esc(row.sla)}</td><td>#{esc(row.action)}</td>" <>
          "<td>#{esc(row.state)}</td><td>#{esc(row.owner)}</td></tr>"
      end)

    summary =
      if analytics do
        "<p>Types: #{analytics.types} - Critical: #{analytics.critical_types} - " <>
          "Host score: #{analytics.host_score} (#{esc(analytics.host_tag)})</p>"
      else
        ""
      end

    """
    <!DOCTYPE html>
    <html lang="en"><head><meta charset="utf-8">
    <title>Illuminati DwB Monitoring Report</title>
    <style>body{font-family:system-ui,sans-serif;margin:2rem;color:#111}table{border-collapse:collapse}th,td{border:1px solid #ccc;padding:.4rem .6rem;text-align:left}</style>
    </head><body>
    <h1>Illuminati DwB Monitoring Report</h1>
    <p>Generated #{DateTime.utc_now() |> DateTime.to_iso8601()}. Source details are withheld by design.</p>
    #{summary}
    #{assessment_html(assessment)}
    <table><thead><tr><th>Type</th><th>Severity</th><th>Files</th><th>Lines</th><th>SLA</th><th>Action</th><th>State</th><th>Owner</th></tr></thead>
    <tbody>
    #{rows}
    </tbody></table>
    </body></html>
    """
  end

  def pdf(detection, analytics \\ nil, opts \\ []) when is_list(detection) do
    assessment = assessment(detection, opts)

    lines =
      [
        "Illuminati DwB Monitoring Report",
        "Generated #{DateTime.utc_now() |> DateTime.to_iso8601()}",
        "Source details are withheld by design.",
        if(analytics,
          do: "Types: #{analytics.types}  Critical: #{analytics.critical_types}  Host score: #{analytics.host_score} (#{analytics.host_tag})",
          else: ""
        ),
        ""
      ] ++
        Enum.flat_map(assessment.lines, &wrap/1) ++
        [
          "",
          "Type | Severity | Files | Lines | SLA | Action | State | Owner"
        ] ++
        Enum.map(Enum.take(detection, @max_rows), fn row ->
          "#{row.type} | #{row.severity} | #{row.files} | #{row.lines} | #{row.sla} | #{row.action} | #{row.state} | #{row.owner}"
        end)

    build_pdf(lines)
  end

  defp assessment(detection, opts) do
    AEliteEstrangeira.Detection.Phases.scan_assessment(
      detection,
      Keyword.get(opts, :integrity),
      Keyword.get(opts, :verification),
      Keyword.get(opts, :basis, :unverified)
    )
  end

  defp assessment_html(assessment) do
    items = Enum.map_join(assessment.lines, "\n", fn line -> "<li>#{esc(line)}</li>" end)
    "<h2>Assessment</h2><ul>\n#{items}\n</ul>"
  end

  defp wrap(line) do
    line
    |> String.split(" ")
    |> Enum.reduce([""], fn word, [current | rest] ->
      if String.length(current) + String.length(word) + 1 > 95 and current != "" do
        [word, current | rest]
      else
        [String.trim(current <> " " <> word) | rest]
      end
    end)
    |> Enum.reverse()
  end

  defp build_pdf(lines) do
    text =
      lines
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {line, index} ->
        y = 800 - index * 16
        "BT /F1 #{if index == 0, do: 16, else: 10} Tf 40 #{y} Td (#{pdf_escape(line)}) Tj ET"
      end)

    objects = [
      "<< /Type /Catalog /Pages 2 0 R >>",
      "<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
      "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
      "<< /Length #{byte_size(text)} >>\nstream\n#{text}\nendstream",
      "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
    ]

    {body, offsets} =
      Enum.reduce(Enum.with_index(objects, 1), {"%PDF-1.4\n", []}, fn {object, number}, {acc, offsets} ->
        {acc <> "#{number} 0 obj\n#{object}\nendobj\n", offsets ++ [byte_size(acc)]}
      end)

    xref_offset = byte_size(body)

    xref =
      "xref\n0 #{length(objects) + 1}\n0000000000 65535 f \n" <>
        Enum.map_join(offsets, "", fn offset ->
          String.pad_leading(Integer.to_string(offset), 10, "0") <> " 00000 n \n"
        end)

    body <>
      xref <>
      "trailer\n<< /Size #{length(objects) + 1} /Root 1 0 R >>\nstartxref\n#{xref_offset}\n%%EOF\n"
  end

  defp pdf_escape(text) do
    text
    |> to_string()
    |> String.replace("\\", "\\\\")
    |> String.replace("(", "\\(")
    |> String.replace(")", "\\)")
    |> String.replace(~r/[^\x20-\x7E]/, "-")
  end

  defp esc(value) do
    value
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
