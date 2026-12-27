defmodule AEliteEstrangeira.PdfDocument do
  @moduledoc false

  @wrap_width 95
  @page_top 800
  @page_bottom 64
  @line_height 16
  @lines_per_page div(@page_top - @page_bottom, @line_height) + 1
  @body_size 10
  @title_size 16

  def build(lines, opts \\ []) when is_list(lines) do
    title? = Keyword.get(opts, :title, false)

    styled =
      lines
      |> Enum.with_index()
      |> Enum.flat_map(fn {line, index} ->
        {text, size, font} = normalize(line, title? and index == 0)
        Enum.map(wrap(text, size), &{&1, size, font})
      end)

    pages = Enum.chunk_every(styled, @lines_per_page)
    pages = if pages == [], do: [[]], else: pages
    page_count = length(pages)

    kids =
      pages
      |> Enum.with_index()
      |> Enum.map_join(" ", fn {_page, index} -> "#{5 + index * 2} 0 R" end)

    page_objects =
      pages
      |> Enum.with_index(1)
      |> Enum.flat_map(fn {page_lines, page_number} ->
        content_number = 4 + page_number * 2
        text = page_text(page_lines, page_number, page_count)

        [
          "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 842] /Contents #{content_number} 0 R /Resources << /Font << /F1 3 0 R /F2 4 0 R >> >> >>",
          "<< /Length #{byte_size(text)} >>\nstream\n#{text}\nendstream"
        ]
      end)

    objects =
      [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [#{kids}] /Count #{page_count} >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica /Encoding /WinAnsiEncoding >>",
        "<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica-Bold /Encoding /WinAnsiEncoding >>"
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

  defp normalize({text, size, :bold}, _title?), do: {to_string(text), size, "F2"}
  defp normalize({text, size}, _title?), do: {to_string(text), size, "F1"}
  defp normalize(text, true), do: {to_string(text), @title_size, "F1"}
  defp normalize(text, false), do: {to_string(text), @body_size, "F1"}

  defp wrap(line, size) do
    width = max(div(@wrap_width * @body_size, size), 10)

    line
    |> String.split(" ")
    |> Enum.flat_map(&hard_split(&1, width))
    |> Enum.reduce([""], fn word, [current | rest] ->
      if String.length(current) + String.length(word) + 1 > width and current != "" do
        [word, current | rest]
      else
        [String.trim(current <> " " <> word) | rest]
      end
    end)
    |> Enum.reverse()
  end

  defp hard_split(word, width) when byte_size(word) <= width, do: [word]

  defp hard_split(word, width) do
    word
    |> String.graphemes()
    |> Enum.chunk_every(width)
    |> Enum.map(&Enum.join/1)
  end

  defp page_text(lines, page_number, page_count) do
    body =
      lines
      |> Enum.with_index()
      |> Enum.map_join("\n", fn {{line, size, font}, index} ->
        y = @page_top - index * @line_height
        "BT /#{font} #{size} Tf 40 #{y} Td (#{pdf_escape(line)}) Tj ET"
      end)

    body <> "\nBT /F1 9 Tf 40 36 Td (Page #{page_number} of #{page_count}) Tj ET"
  end

  defp pdf_escape(text) do
    text
    |> String.codepoints()
    |> Enum.map_join("", fn
      "\\" -> "\\\\"
      "(" -> "\\("
      ")" -> "\\)"
      <<codepoint::utf8>> when codepoint in 0x20..0x7E -> <<codepoint::utf8>>
      <<codepoint::utf8>> when codepoint in 0xA0..0xFF -> "\\" <> Integer.to_string(codepoint, 8)
      _other -> "-"
    end)
  end
end
