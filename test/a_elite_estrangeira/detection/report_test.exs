defmodule AEliteEstrangeira.Detection.ReportTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Detection.Report

  @detection [
    %{
      type: "Cookies",
      severity: "critical",
      files: 3,
      lines: 42,
      sla: "15 min",
      action: "revoke session",
      state: "observed",
      owner: "unassigned"
    }
  ]
  @analytics %{types: 1, critical_types: 1, host_score: 90, host_tag: "red"}

  test "html report contains table and withholds source" do
    html = Report.html(@detection, @analytics)
    assert html =~ "<!DOCTYPE html>"
    assert html =~ "Cookies"
    assert html =~ "Source details are withheld"
  end

  test "html report escapes values" do
    html = Report.html([%{hd(@detection) | type: "<script>"}], nil)
    refute html =~ "<script>"
    assert html =~ "&lt;script&gt;"
  end

  test "pdf report is a valid pdf document" do
    pdf = Report.pdf(@detection, @analytics)
    assert String.starts_with?(pdf, "%PDF-1.4")
    assert pdf =~ "%%EOF"
    assert pdf =~ "Cookies"
    assert pdf =~ "xref"
  end

  test "report declares uncertainty instead of presenting unverified rows as settled" do
    html = Report.html(@detection, @analytics)
    assert html =~ "Assessment"
    assert html =~ "chances about even (50%, give or take about 10%)"
    assert html =~ "Confidence: low"
    assert html =~ "Unknown: file contents were not inspected"
    assert html =~ "Not impacted: not assessed"
  end

  test "verified complete report is probable with moderate confidence" do
    opts = [
      integrity: AEliteEstrangeira.Detection.Phases.collection(3, %{}),
      verification: %{verified: true, mismatches: []},
      basis: :scan
    ]

    html = Report.html(@detection, @analytics, opts)
    assert html =~ "probable (75%, give or take about 12%)"
    assert html =~ "Confidence: moderate"
    assert Report.pdf(@detection, @analytics, opts) =~ "Judgment"
  end

  test "long assessment paginates into a structurally valid multi-page pdf" do
    gaps =
      for n <- 1..120 do
        "gap #{n} " <>
          String.duplicate("uncollected material needs a new complete collection ", 3)
      end

    opts = [
      integrity: %{complete: false, gaps: gaps},
      verification: %{verified: false, mismatches: ["totals were not rechecked"]},
      basis: :scan
    ]

    pdf = Report.pdf(@detection, @analytics, opts)

    assert String.starts_with?(pdf, "%PDF-1.4\n")
    assert String.ends_with?(pdf, "%%EOF\n")

    [_, kids, count] = Regex.run(~r|/Type /Pages /Kids \[([^\]]+)\] /Count (\d+)|, pdf)
    count = String.to_integer(count)
    assert count > 1
    kid_refs = Regex.scan(~r/(\d+) 0 R/, kids) |> Enum.map(fn [_, n] -> String.to_integer(n) end)
    assert length(kid_refs) == count

    page_objects = Regex.scan(~r|/Type /Page /Parent 2 0 R|, pdf)
    assert length(page_objects) == count

    for kid <- kid_refs do
      assert pdf =~ "#{kid} 0 obj\n<< /Type /Page /Parent 2 0 R"
    end

    assert pdf =~ "(Page 1 of #{count})"
    assert pdf =~ "(Page #{count} of #{count})"
    assert pdf =~ "gap 120"
    assert pdf =~ "Cookies"

    [_, size, startxref] =
      Regex.run(~r|trailer\n<< /Size (\d+) /Root 1 0 R >>\nstartxref\n(\d+)\n%%EOF|, pdf)

    size = String.to_integer(size)
    startxref = String.to_integer(startxref)
    assert binary_part(pdf, startxref, 5) == "xref\n"

    xref = binary_part(pdf, startxref, byte_size(pdf) - startxref)
    [_, xref_count] = Regex.run(~r/\Axref\n0 (\d+)\n/, xref)
    assert String.to_integer(xref_count) == size

    offsets =
      Regex.scan(~r/^(\d{10}) 00000 n $/m, xref)
      |> Enum.map(fn [_, offset] -> String.to_integer(offset) end)

    assert length(offsets) == size - 1

    offsets
    |> Enum.with_index(1)
    |> Enum.each(fn {offset, number} ->
      assert binary_part(pdf, offset, byte_size("#{number} 0 obj")) == "#{number} 0 obj"
    end)
  end

  test "pdf hard-splits a single overlong token instead of overflowing the page" do
    token = String.duplicate("a", 300)

    opts = [
      integrity: %{complete: false, gaps: [token]},
      verification: %{verified: true, mismatches: []},
      basis: :scan
    ]

    pdf = Report.pdf(@detection, @analytics, opts)
    assert pdf =~ String.duplicate("a", 95)
    refute pdf =~ String.duplicate("a", 96)
  end

  test "empty detection still reports" do
    assert Report.html([], nil) =~ "Illuminati DwB Monitoring Report"
    assert String.starts_with?(Report.pdf([], nil), "%PDF-")
  end
end
