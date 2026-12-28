defmodule AEliteEstrangeira.Detection.ScanHistory do
  @moduledoc false

  require Logger

  alias AEliteEstrangeira.Detection.DetectionLifecycle
  alias AEliteEstrangeira.OperatorTool

  @record_timeout_ms 15_000

  def new_scan_ref do
    :crypto.strong_rand_bytes(16) |> Base.encode16(case: :lower)
  end

  def folder_hash(folder) when is_binary(folder) do
    normalized =
      folder
      |> String.replace("\\", "/")
      |> String.trim_trailing("/")
      |> String.downcase()

    :crypto.hash(:sha256, normalized) |> Base.encode16(case: :lower)
  end

  def folder_hash(_folder), do: folder_hash("")

  def scan_payload(scan) when is_map(scan) do
    detection = Map.get(scan, :detection) || []
    analytics = Map.get(scan, :analytics) || %{}
    integrity = Map.get(scan, :integrity) || %{}
    verification = Map.get(scan, :verification) || %{}
    processing = Map.get(scan, :processing) || %{}

    %{
      kind: "scan",
      scan_ref: Map.get(scan, :scan_ref),
      folder_hash: folder_hash(Map.get(scan, :folder)),
      scanned_at: Map.get(scan, :scanned_at) || DateTime.utc_now() |> DateTime.to_iso8601(),
      duration_ms: count(Map.get(scan, :duration_ms)),
      files_collected: count(Map.get(scan, :files_collected)),
      total_lines: count(Map.get(scan, :total_lines)),
      types_count: count(Map.get(analytics, :types) || length(detection)),
      critical_types: count(Map.get(analytics, :critical_types)),
      host_score: count(Map.get(analytics, :host_score)),
      host_tag: text(Map.get(analytics, :host_tag), 30),
      complete: Map.get(integrity, :complete) == true,
      verified: Map.get(verification, :verified) == true,
      skipped_total: count(Map.get(integrity, :skipped_total)),
      duplicates_count: count(Map.get(processing, :duplicates)),
      invalid_count: count(Map.get(processing, :invalid)),
      evidence_sha256: text(Map.get(analytics, :evidence_sha256), 64),
      detections: Enum.map(detection, &detection_row/1)
    }
  end

  def report_payload(scan_ref, report_kind, rows_count) do
    %{
      kind: "report",
      scan_ref: scan_ref,
      report_kind: text(report_kind, 20),
      gate_result: "approved",
      rows_count: count(rows_count)
    }
  end

  def detection_state_payload(scan_ref, detection) when is_list(detection) do
    %{
      kind: "detection_state",
      scan_ref: scan_ref,
      detections:
        Enum.map(detection, fn row ->
          %{
            category: DetectionLifecycle.normalize_type(Map.get(row, :type)),
            state: DetectionLifecycle.normalize_state(Map.get(row, :state)),
            status: text(Map.get(row, :status), 30),
            acknowledged_at: text(Map.get(row, :acknowledged_at), 40)
          }
        end)
    }
  end

  def record_async(payload, opts \\ []) when is_map(payload) do
    if enabled?(opts) do
      Task.start(fn -> record(payload, opts) end)
      :ok
    else
      :skipped
    end
  rescue
    _ -> :skipped
  end

  def record(payload, opts \\ []) when is_map(payload) do
    runner = Keyword.get(opts, :runner, &OperatorTool.run/3)

    case runner.("dwb_scan_history", payload, @record_timeout_ms) do
      {:ok, %{"ok" => true} = result} ->
        {:ok, result}

      {:ok, result} ->
        Logger.warning("dwb scan history record rejected kind=#{payload[:kind]}")
        {:error, result}

      {:error, reason} ->
        Logger.warning("dwb scan history record failed kind=#{payload[:kind]}")
        {:error, reason}
    end
  rescue
    error ->
      Logger.warning("dwb scan history record error kind=#{payload[:kind]}")
      {:error, Exception.message(error)}
  end

  def enabled?(opts \\ []) do
    Keyword.get(opts, :enabled, database_configured?())
  end

  defp database_configured? do
    System.get_env("ELITE_DATABASE_DISABLED") != "1" and
      System.get_env("ELITE_DATABASE_SERVICE") not in [nil, ""]
  end

  defp detection_row(row) do
    %{
      category: DetectionLifecycle.normalize_type(Map.get(row, :type)),
      severity: text(Map.get(row, :severity), 20),
      sla: text(Map.get(row, :sla), 30),
      action: text(Map.get(row, :action), 60),
      state: DetectionLifecycle.normalize_state(Map.get(row, :state)),
      status: text(Map.get(row, :status), 30),
      files_count: count(Map.get(row, :files)),
      lines_count: count(Map.get(row, :lines)),
      detected_at: text(Map.get(row, :detected_at), 40)
    }
  end

  defp count(value) when is_integer(value) and value > 0, do: value
  defp count(_value), do: 0

  defp text(value, limit) when is_binary(value), do: String.slice(value, 0, limit)
  defp text(_value, _limit), do: nil
end
