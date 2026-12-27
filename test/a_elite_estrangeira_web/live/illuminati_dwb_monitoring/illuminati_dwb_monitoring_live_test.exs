defmodule AEliteEstrangeiraWeb.IlluminatiDwbMonitoringLiveTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  import ExUnit.CaptureLog
  import Phoenix.LiveViewTest

  alias AEliteEstrangeira.Alerts

  setup do
    old_allowed =
      Application.get_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders)

    Application.delete_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders)

    on_exit(fn ->
      if old_allowed == nil,
        do: Application.delete_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders),
        else:
          Application.put_env(
            :a_elite_estrangeira,
            :dwb_monitoring_allowed_folders,
            old_allowed
          )
    end)

    scan_dir =
      System.tmp_dir!()
      |> Path.join("a_elite_scan_#{System.unique_integer([:positive])}")
      |> String.replace("\\", "/")

    File.rm_rf!(scan_dir)
    File.mkdir_p!(Path.join(scan_dir, "sub"))
    File.write!(Path.join(scan_dir, "a.log"), "one\ntwo\nthree\n")
    File.write!(Path.join(scan_dir, "b.txt"), "first\nsecond\n")
    File.write!(Path.join(scan_dir, "c.md"), "ignored\n")
    File.write!(Path.join([scan_dir, "sub", "d.log"]), "deep\n")
    on_exit(fn -> File.rm_rf!(scan_dir) end)
    {:ok, scan_dir: scan_dir}
  end

  setup do
    old_level = Logger.level()
    Logger.configure(level: :info)
    Alerts.reset()
    on_exit(fn -> Logger.configure(level: old_level) end)
    :ok
  end

  test "GET /illuminati-dwb-monitoring renders the explorer", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/illuminati-dwb-monitoring")
    refute html =~ ~s(id="scan-planning")
    refute html =~ "Browse to a folder or disk"

    body = build_conn() |> get("/api/v1/dwb-monitoring") |> json_response(200)
    planning = Enum.join(body["planning"], "\n")
    assert planning =~ "Seeking: .log and .txt files"
    assert planning =~ "contents are not inspected"
    assert body["actions"] == ["simulate_dispatch"]
  end

  test "navigate lists the subfolders and parent goes back", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})
    assert has_element?(view, "p", "Current: #{scan_dir}")
    assert has_element?(view, "button", "sub")

    view
    |> element("button", "sub")
    |> render_click()

    assert has_element?(view, "p", "Current: #{Path.join(scan_dir, "sub")}")

    view
    |> element("button", "Up")
    |> render_click()

    assert has_element?(view, "p", "Current: #{scan_dir}")
  end

  test "scan lists the log files", %{conn: conn, scan_dir: scan_dir} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "Folder: #{scan_dir}")
    assert has_element?(view, "p", "3 log files — 6 lines")
    assert has_element?(view, "li", "a.log")
    assert has_element?(view, "li", "b.txt")
    assert has_element?(view, "li", "sub/d.log")
    refute has_element?(view, "li", "c.md")
  end

  test "scan skips a file larger than 10 MB", %{conn: conn, scan_dir: scan_dir} do
    File.write!(Path.join(scan_dir, "big.log"), String.duplicate("x", 10_485_761))

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "3 log files — 6 lines")
    refute has_element?(view, "li", "big.log")
  end

  test "navigate rejects a path outside the offered drives", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => "Q:/secret"})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Current: Q:/secret")
  end

  test "navigate with a newline in the path does not forge a log line", %{conn: conn} do
    log =
      capture_log(fn ->
        {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

        render_click(view, "navigate", %{"path" => "Q:/secret\nfake audit line"})
        assert has_element?(view, "p", "Cannot open the selected folder")
        Process.sleep(50)
      end)

    assert log =~ "dwb_monitoring navigate path=Q:/secret fake audit line rejected"
    refute log =~ "Q:/secret\nfake audit line"
  end

  test "scan rejects a path outside the offered drives", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "scan", %{"path" => "Q:/secret"})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Folder: Q:/secret")
  end

  test "navigate and scan reject a path that escapes the allowed folder with ..", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    outside = Path.join(Path.dirname(scan_dir), "outside_#{System.unique_integer([:positive])}")
    File.mkdir_p!(outside)
    File.write!(Path.join(outside, "secret.log"), "secret\n")
    on_exit(fn -> File.rm_rf!(outside) end)

    Application.put_env(
      :a_elite_estrangeira,
      :dwb_monitoring_allowed_folders,
      [scan_dir]
    )

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    escaped = scan_dir <> "/sub/../../" <> Path.basename(outside)
    render_click(view, "navigate", %{"path" => escaped})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Current: #{escaped}")

    render_click(view, "scan", %{"path" => escaped})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Folder: #{escaped}")
  end

  test "navigate rejects a path through a symlink inside the allowed folder", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    outside = Path.join(Path.dirname(scan_dir), "outside_#{System.unique_integer([:positive])}")
    File.mkdir_p!(outside)
    File.write!(Path.join(outside, "secret.log"), "secret\n")
    on_exit(fn -> File.rm_rf!(outside) end)

    link = Path.join(scan_dir, "link")

    if File.ln_s(outside, link) == :ok do
      on_exit(fn -> File.rmdir(link) end)
      Application.put_env(
        :a_elite_estrangeira,
        :dwb_monitoring_allowed_folders,
        [scan_dir]
      )

      {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

      render_click(view, "navigate", %{"path" => link})
      assert has_element?(view, "p", "Cannot open the selected folder")
      refute has_element?(view, "p", "Current: #{link}")
    end
  end

  test "allowlist set to the folder lets navigate and scan", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    Application.put_env(
      :a_elite_estrangeira,
      :dwb_monitoring_allowed_folders,
      [scan_dir]
    )

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})
    assert has_element?(view, "p", "Current: #{scan_dir}")

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "Folder: #{scan_dir}")
  end

  test "allowlist set to another folder rejects navigate and scan", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    Application.put_env(
      :a_elite_estrangeira,
      :dwb_monitoring_allowed_folders,
      [Path.join(scan_dir, "elsewhere")]
    )

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Current: #{scan_dir}")

    render_click(view, "scan", %{"path" => scan_dir})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Folder: #{scan_dir}")
  end

  test "parent does not leave the allowed folder", %{conn: conn, scan_dir: scan_dir} do
    Application.put_env(
      :a_elite_estrangeira,
      :dwb_monitoring_allowed_folders,
      [scan_dir]
    )

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})
    assert has_element?(view, "p", "Current: #{scan_dir}")

    view
    |> element("button", "Up")
    |> render_click()

    refute has_element?(view, "p", "Current: #{Path.dirname(scan_dir)}")
  end

  test "export renders a save link with the scan results as JSON", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    html =
      view
      |> element("button", "Export results")
      |> render_click()

    filename = "dwb-monitoring-#{Path.basename(scan_dir)}.json"

    assert has_element?(view, "a[download='#{filename}']", "Save #{filename}")

    [_, base64] =
      Regex.run(~r/href="data:application\/json;base64,([^"]+)"/, html)

    data = base64 |> Base.decode64!() |> Jason.decode!()
    assert data["folder"] == scan_dir
    assert data["total_lines"] == 6
    assert length(data["files"]) == 3
  end

  test "export before any scan shows an error instead of crashing", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    html = render_click(view, "export")
    assert html =~ "Scan a folder first"
    refute has_element?(view, "p", "Folder: ")
  end

  test "export does not include a content hash for each file", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    html =
      view
      |> element("button", "Export results")
      |> render_click()

    [_, base64] =
      Regex.run(~r/href="data:application\/json;base64,([^"]+)"/, html)

    data = base64 |> Base.decode64!() |> Jason.decode!()
    [first | _] = data["files"]
    assert is_integer(first["mtime"])
    refute Map.has_key?(first, "sha256")
  end

  test "a second scan within 5 seconds is rejected", %{conn: conn, scan_dir: scan_dir} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "3 log files — 6 lines")

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "Wait a few seconds before scanning again")
  end

  test "a failed scan clears the previous scan results", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "Folder: #{scan_dir}")
    assert has_element?(view, "p", "3 log files — 6 lines")

    Process.sleep(5_100)

    render_click(view, "scan", %{"path" => "Q:/secret"})
    assert has_element?(view, "p", "Cannot open the selected folder")
    refute has_element?(view, "p", "Folder: #{scan_dir}")
    refute has_element?(view, "p", "3 log files — 6 lines")
  end

  test "a cooldown scan clears the previous scan results", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "Folder: #{scan_dir}")

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "Wait a few seconds before scanning again")
    refute has_element?(view, "p", "Folder: #{scan_dir}")
    refute has_element?(view, "p", "3 log files — 6 lines")
  end

  test "scan does not descend past depth 10", %{conn: conn, scan_dir: scan_dir} do
    deep = Enum.reduce(1..12, scan_dir, fn n, acc -> Path.join(acc, "level#{n}") end)
    File.mkdir_p!(deep)
    File.write!(Path.join(deep, "deep.log"), "too deep\n")

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")

    render_click(view, "navigate", %{"path" => scan_dir})

    view
    |> element("button", "Scan this folder")
    |> render_click()

    assert has_element?(view, "p", "3 log files — 6 lines")
    refute has_element?(view, "li", "deep.log")
  end

  test "incomplete collection blocks report, export and dispatch", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    File.write!(Path.join(scan_dir, "cookies.log"), "a\n")
    File.write!(Path.join(scan_dir, "big.log"), String.duplicate("x", 10_485_761))

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")
    render_click(view, "navigate", %{"path" => scan_dir})
    view |> element("button", "Scan this folder") |> render_click()

    html = render(view)
    assert html =~ "Collection: incomplete"
    assert html =~ "size limit"
    assert html =~ "Analysis verification: verified"
    assert html =~ "chances about even (50%"

    view |> element("button", "Generate HTML report") |> render_click()
    assert render(view) =~ "Blocked:"
    refute has_element?(view, "a", "Save dwb-monitoring-report.html")

    view |> element("button", "Export results") |> render_click()
    assert render(view) =~ "Blocked:"

    view |> element("button", "Simulate SIEM dispatch") |> render_click()
    html = render(view)
    assert html =~ "no alert dispatched"
    assert html =~ "Deliveries simulated: 0"
  end

  test "complete verified scan declares probable assessment", %{
    conn: conn,
    scan_dir: scan_dir
  } do
    File.write!(Path.join(scan_dir, "cookies.log"), "a\n")

    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")
    render_click(view, "navigate", %{"path" => scan_dir})
    view |> element("button", "Scan this folder") |> render_click()

    html = render(view)
    assert html =~ "Collection: complete"
    assert html =~ "Processing:"
    assert html =~ "probable (75%, give or take about 12%)"
    assert html =~ "Confidence: moderate"
  end
end
