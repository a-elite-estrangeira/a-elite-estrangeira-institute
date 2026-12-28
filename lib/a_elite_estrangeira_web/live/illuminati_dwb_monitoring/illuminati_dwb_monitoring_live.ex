defmodule AEliteEstrangeiraWeb.IlluminatiDwbMonitoringLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  require Logger

  alias AEliteEstrangeira.AccessControl
  alias AEliteEstrangeira.Alerts
  alias AEliteEstrangeira.EtsRegistry
  alias AEliteEstrangeira.Detection.DetectionLifecycle
  alias AEliteEstrangeira.Detection.Phases
  alias AEliteEstrangeira.Detection.ScanHistory

  @max_scan_files 10_000
  @max_scan_depth 10
  @scan_cooldown_ms 5_000
  @max_file_size 10_485_760
  @scan_deadline_ms 60_000

  @impl true
  def mount(_params, session, socket) do
    socket =
      if connected?(socket) do
        AEliteEstrangeira.SurfaceBackend.register(:dwb_monitoring)

        attach_hook(socket, :backend_snapshot, :after_render, fn socket ->
          AEliteEstrangeira.SurfaceBackend.put_snapshot(
            :dwb_monitoring,
            scan_snapshot(socket.assigns)
          )

          socket
        end)
      else
        socket
      end

    {:ok,
     assign(socket,
       account_id: session["account_id"],
       current_path: nil,
       entries: allowed_folders(),
       folder: nil,
       files: [],
       total_lines: 0,
       detection: [],
       analytics: nil,
       error: nil,
       download_href: nil,
       download_filename: nil,
       report_href: nil,
       report_filename: nil,
       dispatch: nil,
       planning: Phases.planning_lines(),
       integrity: nil,
       processing: nil,
       verification: nil,
       assessment: nil,
       scan_ref: nil,
       last_scan_at: nil
     )}
  end

  def allowed_folders do
    case Application.get_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders) do
      folders when is_list(folders) and folders != [] ->
        Enum.map(folders, &normalize_path/1)

      _ ->
        list_drives()
    end
  end

  @impl true
  def handle_event("navigate", %{"path" => path}, socket) do
    path = normalize_path(path)

    if allowed_path?(path) do
      case list_subdirs(path) do
        {:ok, entries} ->
          Logger.info("dwb_monitoring navigate path=#{Alerts.sanitize(path)} ok")
          {:noreply, assign(socket, current_path: path, entries: entries, error: nil)}

        {:error, reason} ->
          Logger.warning(
            "dwb_monitoring navigate path=#{Alerts.sanitize(path)} error=#{inspect(reason)}"
          )

          {:noreply, assign(socket, error: "Cannot open the selected folder")}
      end
    else
      Logger.warning("dwb_monitoring navigate path=#{Alerts.sanitize(path)} rejected")
      Alerts.record("path", "rejected", path, "denied")
      {:noreply, assign(socket, error: "Cannot open the selected folder")}
    end
  end

  def handle_event("parent", _params, socket) do
    case socket.assigns.current_path do
      nil ->
        {:noreply, socket}

      path ->
        parent = path |> Path.dirname() |> normalize_path()

        cond do
          parent == path ->
            {:noreply, assign(socket, current_path: nil, entries: allowed_folders(), error: nil)}

          allowed_path?(parent) ->
            case list_subdirs(parent) do
              {:ok, entries} ->
                Logger.info("dwb_monitoring navigate path=#{Alerts.sanitize(parent)} ok")
                {:noreply, assign(socket, current_path: parent, entries: entries, error: nil)}

              {:error, reason} ->
                Logger.warning(
                  "dwb_monitoring navigate path=#{Alerts.sanitize(parent)} error=#{inspect(reason)}"
                )

                {:noreply, assign(socket, error: "Cannot open the selected folder")}
            end

          true ->
            Logger.warning("dwb_monitoring navigate path=#{Alerts.sanitize(parent)} rejected")
            Alerts.record("path", "rejected", parent, "denied")

            {:noreply, assign(socket, current_path: nil, entries: allowed_folders(), error: nil)}
        end
    end
  end

  def handle_event("scan", %{"path" => path}, socket) do
    path = normalize_path(path)
    now = System.monotonic_time(:millisecond)
    last_scan_at = socket.assigns[:last_scan_at]

    cond do
      last_scan_at && now - last_scan_at < @scan_cooldown_ms ->
        Logger.warning("dwb_monitoring scan path=#{Alerts.sanitize(path)} cooldown")

        {:noreply, clear_scan(socket, "Wait a few seconds before scanning again")}

      allowed_path?(path) ->
        scan_started_at = System.monotonic_time(:millisecond)
        deadline = scan_started_at + @scan_deadline_ms
        {processing, skipped} = scan_path(path, deadline)
        files = processing.files

        integrity =
          Phases.collection(length(files), Map.put(skipped, :invalid, processing.invalid))

        detection = detection_summary(files)
        analytics = AEliteEstrangeira.Detection.Analytics.detection_summary(detection)
        verification = Phases.verify_analysis(files, detection, analytics)
        total_lines = Enum.reduce(files, 0, fn file, acc -> acc + file.lines end)

        Logger.info(
          "dwb_monitoring scan path=#{Alerts.sanitize(path)} files=#{length(files)} lines=#{total_lines} skipped=#{integrity.skipped_total} complete=#{integrity.complete} verified=#{verification.verified}"
        )

        Alerts.record("scan", "completed", path, "ok")
        scan_ref = ScanHistory.new_scan_ref()

        ScanHistory.record_async(
          ScanHistory.scan_payload(%{
            scan_ref: scan_ref,
            folder: path,
            duration_ms: System.monotonic_time(:millisecond) - scan_started_at,
            files_collected: length(files),
            total_lines: total_lines,
            detection: detection,
            analytics: analytics,
            integrity: integrity,
            verification: verification,
            processing: processing
          })
        )

        {:noreply,
         assign(socket,
           folder: path,
           files: files,
           detection: detection,
           analytics: analytics,
           integrity: integrity,
           processing: Map.delete(processing, :files),
           verification: verification,
           assessment: Phases.scan_assessment(detection, integrity, verification, :scan),
           scan_ref: scan_ref,
           total_lines: total_lines,
           download_href: nil,
           download_filename: nil,
           report_href: nil,
           report_filename: nil,
           dispatch: nil,
           error: nil,
           last_scan_at: now
         )}

      true ->
        Logger.warning("dwb_monitoring scan path=#{Alerts.sanitize(path)} rejected")
        Alerts.record("path", "rejected", path, "denied")

        {:noreply, clear_scan(socket, "Cannot open the selected folder")}
    end
  end

  def handle_event("export", _params, socket) do
    case dissemination_gate(socket) do
      {:error, message} ->
        {:noreply, assign(socket, error: message, download_href: nil, download_filename: nil)}

      :ok ->
        folder = socket.assigns.folder

        data = %{
          folder: folder,
          files: socket.assigns.files,
          detection: socket.assigns.detection,
          total_lines: socket.assigns.total_lines,
          analytics: socket.assigns.analytics,
          planning: socket.assigns.planning,
          integrity: socket.assigns.integrity,
          processing: socket.assigns.processing,
          verification: socket.assigns.verification,
          assessment: socket.assigns.assessment
        }

        Logger.info(
          "dwb_monitoring export folder=#{Alerts.sanitize(folder)} files=#{length(socket.assigns.files)} lines=#{socket.assigns.total_lines}"
        )

        Alerts.record("export", "download", folder, "ok")

        ScanHistory.record_async(
          ScanHistory.report_payload(
            socket.assigns.scan_ref,
            "json",
            length(socket.assigns.detection)
          )
        )

        filename = "dwb-monitoring-#{folder_name(folder)}.json"

        href =
          AEliteEstrangeiraWeb.DownloadLink.data_uri(filename, Jason.encode!(data, pretty: true))

        {:noreply, assign(socket, download_href: href, download_filename: filename)}
    end
  end

  def handle_event("simulate_dispatch", _params, socket) do
    dispatch =
      AEliteEstrangeira.Detection.SiemDispatcher.simulate(
        socket.assigns.detection,
        AEliteEstrangeira.WhatsApp.Workspace.users(),
        min_severity: "medium",
        gate: true,
        integrity: socket.assigns.integrity,
        verification: socket.assigns.verification,
        basis: :scan
      )

    {:noreply, assign(socket, dispatch: dispatch)}
  end

  def handle_event("report_html", _params, socket) do
    report(socket, "html")
  end

  def handle_event("report_pdf", _params, socket) do
    report(socket, "pdf")
  end

  def handle_event("advance", %{"type" => type}, socket) do
    detection =
      Enum.map(socket.assigns.detection, fn row ->
        if row.type == type, do: DetectionLifecycle.transition(row), else: row
      end)

    save_detection(socket, detection)
    {:noreply, reverify(socket, detection)}
  end

  def handle_event("ack", %{"type" => type}, socket) do
    detection =
      Enum.map(socket.assigns.detection, fn row ->
        if row.type == type, do: DetectionLifecycle.acknowledge(row), else: row
      end)

    save_detection(socket, detection)
    {:noreply, reverify(socket, detection)}
  end

  defp scan_snapshot(assigns) do
    %{
      current_path: assigns.current_path,
      folder: assigns.folder,
      files: length(assigns.files),
      total_lines: assigns.total_lines,
      detection: assigns.detection,
      analytics: assigns.analytics,
      integrity: assigns.integrity,
      processing: assigns.processing,
      verification: assigns.verification,
      assessment: assigns.assessment,
      dispatch: assigns.dispatch,
      scan_ref: assigns.scan_ref,
      error: assigns.error
    }
  end

  defp reverify(socket, detection) do
    verification =
      Phases.verify_analysis(socket.assigns.files, detection, socket.assigns.analytics)

    assign(socket,
      detection: detection,
      verification: verification,
      assessment: Phases.scan_assessment(detection, socket.assigns.integrity, verification, :scan)
    )
  end

  defp clear_scan(socket, error) do
    assign(socket,
      folder: nil,
      files: [],
      detection: [],
      analytics: nil,
      integrity: nil,
      processing: nil,
      verification: nil,
      assessment: nil,
      scan_ref: nil,
      total_lines: 0,
      download_href: nil,
      download_filename: nil,
      report_href: nil,
      report_filename: nil,
      dispatch: nil,
      error: error
    )
  end

  defp dissemination_gate(socket) do
    kpi_opts = [account_id: socket.assigns[:account_id], surface: "dwb_monitoring"]

    cond do
      AccessControl.access_state(socket.assigns[:account_id]) != :active ->
        AccessControl.record_kpi("export_gate_denied", kpi_opts)
        AccessControl.record_kpi("copy_denied", kpi_opts)
        {:error, "Access is locked or paused"}

      socket.assigns.folder == nil ->
        AccessControl.record_kpi("export_gate_denied", kpi_opts)
        {:error, "Scan a folder first"}

      true ->
        case Phases.gate(socket.assigns.integrity, socket.assigns.verification) do
          :ok ->
            AccessControl.record_kpi("export_gate_approved", kpi_opts)
            :ok

          {:error, reasons} ->
            AccessControl.record_kpi("export_gate_denied", kpi_opts)
            {:error, "Blocked: " <> Enum.join(reasons, " ")}
        end
    end
  end

  defp save_detection(socket, detection) do
    if socket.assigns.scan_ref do
      ScanHistory.record_async(
        ScanHistory.detection_state_payload(socket.assigns.scan_ref, detection)
      )
    end

    :ok
  end

  defp report(socket, kind) do
    case dissemination_gate(socket) do
      {:error, message} ->
        {:noreply, assign(socket, error: message, report_href: nil, report_filename: nil)}

      :ok ->
        filename = "dwb-monitoring-report.#{kind}"

        opts = [
          integrity: socket.assigns.integrity,
          verification: socket.assigns.verification,
          basis: :scan
        ]

        content =
          if kind == "html" do
            AEliteEstrangeira.Detection.Report.html(
              socket.assigns.detection,
              socket.assigns.analytics,
              opts
            )
          else
            AEliteEstrangeira.Detection.Report.pdf(
              socket.assigns.detection,
              socket.assigns.analytics,
              opts
            )
          end

        href = AEliteEstrangeiraWeb.DownloadLink.data_uri(filename, content)

        ScanHistory.record_async(
          ScanHistory.report_payload(
            socket.assigns.scan_ref,
            kind,
            length(socket.assigns.detection)
          )
        )

        {:noreply, assign(socket, report_href: href, report_filename: filename, error: nil)}
    end
  end

  defp normalize_path(path) do
    String.replace(path, "\\", "/")
  end

  defp allowed_path?(path) do
    case canonical_path(path) do
      nil ->
        false

      canonical ->
        Enum.any?(allowed_folders(), fn folder ->
          case canonical_path(folder) do
            nil ->
              false

            canonical_folder ->
              folder = String.trim_trailing(canonical_folder, "/")
              canonical == folder or String.starts_with?(canonical, folder <> "/")
          end
        end)
    end
  end

  defp canonical_path(path) do
    if Path.type(path) == :absolute do
      path
      |> Path.expand()
      |> normalize_path()
      |> resolve_links(0)
    end
  end

  defp resolve_links(path, hops) when hops < 40 do
    case split_symlink(Path.split(path)) do
      nil ->
        path

      {prefix, rest} ->
        resolve_links(Path.join([prefix | rest]), hops + 1)
    end
  end

  defp resolve_links(_path, _hops), do: nil

  defp split_symlink(parts), do: split_symlink(parts, "")

  defp split_symlink([], _acc), do: nil

  defp split_symlink([part | rest], "") do
    split_symlink(rest, part)
  end

  defp split_symlink([part | rest], acc) do
    candidate = Path.join(acc, part)

    case :file.read_link(String.to_charlist(candidate)) do
      {:ok, target} ->
        target = List.to_string(target)

        prefix =
          if Path.type(target) == :absolute do
            target
          else
            Path.join(acc, target)
          end

        {prefix |> Path.expand() |> normalize_path(), rest}

      {:error, _} ->
        split_symlink(rest, candidate)
    end
  end

  defp entry_type(path) do
    case File.lstat(path) do
      {:ok, %{type: type}} -> type
      _ -> :unknown
    end
  end

  defp entry_name(path) do
    case Path.basename(path) do
      "" -> path
      name -> name
    end
  end

  defp list_drives do
    case :os.type() do
      {:win32, _} ->
        for letter <- ?C..?Z,
            path = <<letter, ":/">>,
            File.dir?(path),
            do: path

      _ ->
        ["/"]
    end
  end

  defp list_subdirs(path) do
    throttle()

    case File.ls(path) do
      {:ok, names} ->
        entries =
          names
          |> Enum.map(&Path.join(path, &1))
          |> Enum.map(&normalize_path/1)
          |> Enum.filter(&(entry_type(&1) == :directory))
          |> Enum.sort()

        {:ok, entries}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp scan_path(path, deadline) do
    {paths, collect_skipped} = collect_log_files(path, deadline)
    remaining = max(deadline - System.monotonic_time(:millisecond), 1_000)

    {processing, skipped} =
      paths
      |> Task.async_stream(&read_file(&1, path, deadline),
        max_concurrency: System.schedulers_online(),
        timeout: remaining,
        on_timeout: :kill_task
      )
      |> Enum.reduce({Phases.process_init(), collect_skipped}, fn
        {:ok, {:ok, file}}, {processing, skipped} ->
          {Phases.process_add(processing, file), skipped}

        {:ok, {:skip, reason}}, {processing, skipped} ->
          {processing, bump(skipped, reason)}

        {:exit, _reason}, {processing, skipped} ->
          {processing, bump(skipped, :unreadable)}
      end)

    {Phases.process_finalize(processing), skipped}
  end

  defp bump(skipped, reason), do: Map.update(skipped, reason, 1, &(&1 + 1))

  defp bump_once(skipped, reason), do: Map.put_new(skipped, reason, 1)

  defp collect_log_files(path, deadline) do
    {files, _count, skipped} = collect_log_files(path, 0, {[], 0, %{}}, deadline)
    {Enum.reverse(files), skipped}
  end

  defp collect_log_files(path, depth, {acc, count, skipped}, deadline) do
    cond do
      System.monotonic_time(:millisecond) > deadline ->
        {acc, count, bump_once(skipped, :deadline)}

      true ->
        throttle()

        case File.ls(path) do
          {:ok, names} ->
            Enum.reduce(names, {acc, count, skipped}, fn name, {acc, count, skipped} ->
              full = Path.join(path, name)

              cond do
                count >= @max_scan_files ->
                  {acc, count, bump_once(skipped, :truncated_files)}

                entry_type(full) == :symlink ->
                  {acc, count, bump(skipped, :skipped_links)}

                entry_type(full) == :directory and depth < @max_scan_depth ->
                  collect_log_files(full, depth + 1, {acc, count, skipped}, deadline)

                entry_type(full) == :directory ->
                  {acc, count, bump(skipped, :truncated_depth)}

                entry_type(full) == :regular and log_file?(full) ->
                  {[full | acc], count + 1, skipped}

                true ->
                  {acc, count, skipped}
              end
            end)

          {:error, _reason} ->
            {acc, count, bump(skipped, :unreadable_dirs)}
        end
    end
  end

  defp throttle do
    case AEliteEstrangeira.Backpressure.check(:dwb_monitoring) do
      :ok ->
        :ok

      {:shed, retry_after_ms} ->
        Process.sleep(retry_after_ms)
        throttle()
    end
  end

  defp log_file?(path) do
    String.ends_with?(path, ".log") or String.ends_with?(path, ".txt")
  end

  defp read_file(path, root, deadline) do
    throttle()

    cond do
      System.monotonic_time(:millisecond) > deadline ->
        {:skip, :deadline}

      true ->
        case File.stat(path, time: :posix) do
          {:ok, %{size: size}} when size > @max_file_size ->
            {:skip, :large}

          {:ok, stat} ->
            case count_lines(path) do
              {:ok, lines} ->
                {:ok,
                 %{
                   name: Path.basename(path),
                   path: Path.relative_to(path, root),
                   size: stat.size,
                   lines: lines,
                   mtime: stat.mtime
                 }}

              {:error, _reason} ->
                {:skip, :unreadable}
            end

          {:error, _reason} ->
            {:skip, :unreadable}
        end
    end
  end

  defp count_lines(path) do
    case File.stat(path) do
      {:ok, %{size: size, mtime: mtime}} ->
        key =
          "matrix:lines:" <>
            (:crypto.hash(:sha256, "#{path}:#{size}:#{inspect(mtime)}")
             |> Base.encode16(case: :lower)
             |> binary_part(0, 32))

        case EtsRegistry.get(EtsRegistry, key) do
          {:ok, lines} ->
            {:ok, lines}

          :miss ->
            case count_lines_uncached(path) do
              {:ok, lines} = ok ->
                _ = EtsRegistry.put(EtsRegistry, key, lines, 3_600_000)
                ok

              error ->
                error
            end
        end

      _ ->
        count_lines_uncached(path)
    end
  end

  defp count_lines_uncached(path) do
    lines = File.stream!(path) |> Enum.reduce(0, fn _line, count -> count + 1 end)
    {:ok, lines}
  rescue
    _ -> {:error, :unreadable}
  end

  defp detection_summary(files) do
    files
    |> Enum.group_by(& &1.type)
    |> Enum.map(fn {type, group} ->
      %{severity: severity, sla: sla, action: action} = DetectionLifecycle.for_type(type)
      detected_at = DateTime.utc_now() |> DateTime.to_iso8601()

      %{
        type: type,
        files: length(group),
        lines: Enum.reduce(group, 0, fn file, acc -> acc + file.lines end),
        severity: severity,
        sla: sla,
        action: action,
        state: DetectionLifecycle.initial_state(),
        status: DetectionLifecycle.status_for(DetectionLifecycle.initial_state()),
        owner: "unassigned",
        acknowledged_at: nil,
        transitions: [%{state: DetectionLifecycle.initial_state(), at: detected_at}],
        detected_at: detected_at,
        updated_at: detected_at,
        value: "[REDACTED_PRIVACY_BY_DESIGN]"
      }
    end)
    |> Enum.sort_by(& &1.files, :desc)
  end

  defp folder_name(path) do
    name =
      path
      |> String.trim_trailing("/")
      |> String.trim_trailing("\\")
      |> Path.basename()
      |> String.replace(~r/[^A-Za-z0-9_.-]/, "-")

    if name == "" or name == "-" do
      "disk"
    else
      name
    end
  end
end
