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
          do:
            "Types: #{analytics.types}  Critical: #{analytics.critical_types}  Host score: #{analytics.host_score} (#{analytics.host_tag})",
          else: ""
        ),
        ""
      ] ++
        assessment.lines ++
        [
          "",
          "Type | Severity | Files | Lines | SLA | Action | State | Owner"
        ] ++
        Enum.map(Enum.take(detection, @max_rows), fn row ->
          "#{row.type} | #{row.severity} | #{row.files} | #{row.lines} | #{row.sla} | #{row.action} | #{row.state} | #{row.owner}"
        end)

    AEliteEstrangeira.PdfDocument.build(lines, title: true)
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

  defp esc(value) do
    value
    |> to_string()
    |> String.replace("&", "&amp;")
    |> String.replace("<", "&lt;")
    |> String.replace(">", "&gt;")
    |> String.replace("\"", "&quot;")
  end
end
