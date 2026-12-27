defmodule AEliteEstrangeira.Detection.Report do
  @moduledoc false

  @max_rows 200
  @wrap_width 95
  @page_top 800
  @page_bottom 64
  @line_height 16
  @lines_per_page div(@page_top - @page_bottom, @line_height) + 1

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

    lines
    |> Enum.flat_map(&wrap/1)
    |> build_pdf()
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
    |> to_string()
    |> String.split(" ")
    |> Enum.flat_map(&hard_split/1)
    |> Enum.reduce([""], fn word, [current | rest] ->
      if String.length(current) + String.length(word) + 1 > @wrap_width and current != "" do
        [word, current | rest]
      else
        [String.trim(current <> " " <> word) | rest]
      end
    end)
    |> Enum.reverse()
  end

  defp hard_split(word) when byte_size(word) <= @wrap_width, do: [word]

  defp hard_split(word) do
    word
    |> String.graphemes()
    |> Enum.chunk_every(@wrap_width)
    |> Enum.map(&Enum.join/1)
  end

  defp build_pdf(lines) do
    pages = Enum.chunk_every(lines, @lines_per_page)
    pages = if pages == [], do: [[]], else: pages
    page_count = length(pages)

    kids =
      pages
      |> Enum.with_index()
      |> Enum.map_join(" ", fn {_page, index} -> "#{4 + index * 2} 0 R" end)

    page_objects =
      pages
      |> Enum.with_index(1)
      |> Enum.flat_map(fn {page_lines, page_number} ->
        content_number = 3 + page_number * 2
        text = page_text(page_lines, page_number, page_count)

        [
          "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] /Contents #{content_number} 0 R /Resources << /Font << /F1 3 0 R >> >> >>",
          "<< /Length #{byte_size(text)} >>\nstream\n#{text}\nendstream"
        ]
      end)

    objects =
      [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [#{kids}] /Count #{page_count} >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>"
      ] ++ page_objects

    {body, offsets} =
      Enum.reduce(Enum.with_index(objects, 1), {"%PDF-1.4\n", []}, fn {object, number},
                                                                      {acc, offsets} ->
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

  defp page_text(lines, page_number, page_count) do
    body =
      lines
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {line, index} ->
        y = @page_top - index * @line_height
        size = if page_number == 1 and index == 0, do: 16, else: 10
        "BT /F1 #{size} Tf 40 #{y} Td (#{pdf_escape(line)}) Tj ET"
      end)

    body <> "\nBT /F1 9 Tf 40 36 Td (Page #{page_number} of #{page_count}) Tj ET"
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
