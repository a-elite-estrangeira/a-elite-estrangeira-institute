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

  test "empty detection still reports" do
    assert Report.html([], nil) =~ "Illuminati DwB Monitoring Report"
    assert String.starts_with?(Report.pdf([], nil), "%PDF-")
  end
end
