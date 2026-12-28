defmodule AEliteEstrangeira.Detection.ScanHistoryTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Detection.ScanHistory

  defp detection do
    [
      %{
        type: "Cookies",
        files: 2,
        lines: 30,
        severity: "critical",
        sla: "15 min",
        action: "revoke session",
        state: "observed",
        status: "PENDING_REVOCATION",
        owner: "unassigned",
        acknowledged_at: nil,
        detected_at: "2026-12-28T08:00:00Z",
        value: "[REDACTED_PRIVACY_BY_DESIGN]"
      },
      %{
        type: "Other log",
        files: 1,
        lines: 12,
        severity: "low",
        sla: "24 h",
        action: "record",
        state: "observed",
        status: "PENDING_REVOCATION",
        owner: "unassigned",
        acknowledged_at: nil,
        detected_at: "2026-12-28T08:00:00Z",
        value: "[REDACTED_PRIVACY_BY_DESIGN]"
      }
    ]
  end

  test "scan payload carries hash and counts only, never the folder path" do
    payload =
      ScanHistory.scan_payload(%{
        scan_ref: "0123456789abcdef0123456789abcdef",
        folder: "D:/private/folder",
        duration_ms: 120,
        files_collected: 3,
        total_lines: 42,
        detection: detection(),
        analytics: %{
          types: 2,
          critical_types: 1,
          host_score: 10,
          host_tag: "red",
          evidence_sha256: String.duplicate("a", 64)
        },
        integrity: %{complete: true, skipped_total: 0},
        verification: %{verified: true},
        processing: %{duplicates: 1, invalid: 0, files: [%{path: "cookies.log"}]}
      })

    assert payload.kind == "scan"
    assert payload.folder_hash == ScanHistory.folder_hash("d:\\private\\folder\\")
    assert String.length(payload.folder_hash) == 64
    refute inspect(payload) =~ "private"
    refute inspect(payload) =~ "cookies.log"
    assert payload.complete
    assert payload.verified
    assert payload.duplicates_count == 1

    assert [
             %{
               category: "cookies",
               severity: "critical",
               sla: "15 min",
               files_count: 2,
               lines_count: 30
             },
             %{category: "other_log", severity: "low", sla: "24 h"}
           ] = payload.detections
  end

  test "report and detection state payloads stay inside the gate vocabulary" do
    assert ScanHistory.report_payload("abc", "html", 2) == %{
             kind: "report",
             scan_ref: "abc",
             report_kind: "html",
             gate_result: "approved",
             rows_count: 2
           }

    payload =
      ScanHistory.detection_state_payload("abc", [
        %{
          type: "Cookies",
          state: "validated",
          status: "PENDING_REVOCATION",
          acknowledged_at: "2026-12-28T08:05:00Z"
        }
      ])

    assert payload == %{
             kind: "detection_state",
             scan_ref: "abc",
             detections: [
               %{
                 category: "cookies",
                 state: "validated",
                 status: "PENDING_REVOCATION",
                 acknowledged_at: "2026-12-28T08:05:00Z"
               }
             ]
           }
  end

  test "record failure is reported, never raised" do
    payload = ScanHistory.report_payload("abc", "pdf", 1)

    assert {:error, "down"} =
             ScanHistory.record(payload, runner: fn _, _, _ -> {:error, "down"} end)

    assert {:error, %{"ok" => false}} =
             ScanHistory.record(payload, runner: fn _, _, _ -> {:ok, %{"ok" => false}} end)

    assert {:error, _} =
             ScanHistory.record(payload, runner: fn _, _, _ -> raise "boom" end)

    assert {:ok, %{"ok" => true}} =
             ScanHistory.record(payload,
               runner: fn command, sent, _timeout ->
                 assert command == "dwb_scan_history"
                 assert sent == payload
                 {:ok, %{"ok" => true}}
               end
             )
  end

  test "record_async skips when the database is not configured" do
    assert :skipped =
             ScanHistory.record_async(ScanHistory.report_payload("abc", "json", 0),
               enabled: false
             )
  end

  test "scan ref is random hex" do
    ref = ScanHistory.new_scan_ref()
    assert ref =~ ~r/^[a-f0-9]{32}$/
    assert ScanHistory.new_scan_ref() != ref
  end
end
