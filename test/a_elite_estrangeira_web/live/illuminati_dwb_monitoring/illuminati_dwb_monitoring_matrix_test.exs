defmodule AEliteEstrangeiraWeb.IlluminatiDwbMonitoringMatrixTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    old = Application.get_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders)

    dir =
      Path.join(System.tmp_dir!(), "dwb_matrix_#{System.unique_integer([:positive])}")
      |> String.replace("\\", "/")

    File.rm_rf!(dir)
    File.mkdir_p!(dir)
    Application.put_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders, [dir])

    on_exit(fn ->
      File.rm_rf!(dir)

      if old == nil,
        do: Application.delete_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders),
        else: Application.put_env(:a_elite_estrangeira, :dwb_monitoring_allowed_folders, old)
    end)

    {:ok, dir: dir}
  end

  defp scan(conn, dir) do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")
    render_click(view, "navigate", %{"path" => dir})
    view |> element("button", "Scan this folder") |> render_click()
    view
  end

  test "all detection types severities sla and actions render", %{conn: conn, dir: dir} do
    for name <-
          ~w(cookies.log passwords.log autofill.log information.log domain.log google.log notice.log history.log login.log other.log) do
      File.write!(Path.join(dir, name), "a\nb\n")
    end

    view = scan(conn, dir)
    html = render(view)

    for expected <- [
          "Cookies",
          "Passwords",
          "Autofill",
          "Information",
          "Domain detect",
          "Google accounts",
          "Notice",
          "History",
          "Logins",
          "Other log",
          "critical",
          "high",
          "medium",
          "low",
          "15 min",
          "1 h",
          "4 h",
          "24 h",
          "revoke session",
          "force reset",
          "notify owner",
          "record",
          "observed",
          "unassigned",
          "pending",
          "Analytics:"
        ] do
      assert html =~ expected, "missing #{expected}"
    end
  end

  test "empty folder scans to zero", %{conn: conn, dir: dir} do
    view = scan(conn, dir)
    assert has_element?(view, "p", "0 log files — 0 lines")
  end

  test "folder without logs scans to zero", %{conn: conn, dir: dir} do
    File.write!(Path.join(dir, "notes.md"), "x\n")
    File.write!(Path.join(dir, "image.png"), "x")
    view = scan(conn, dir)
    assert has_element?(view, "p", "0 log files — 0 lines")
  end

  test "many logs aggregate counts", %{conn: conn, dir: dir} do
    for i <- 1..50, do: File.write!(Path.join(dir, "cookies-#{i}.log"), "a\nb\nc\n")
    view = scan(conn, dir)
    assert has_element?(view, "p", "50 log files — 150 lines")
    assert render(view) =~ "Cookies"
  end

  test "advance walks every lifecycle state and stops at the end", %{conn: conn, dir: dir} do
    File.write!(Path.join(dir, "cookies.log"), "a\n")
    view = scan(conn, dir)

    for state <-
          ~w(validated correlated notified revocation_requested revoked swept eradicated monitored_for_recurrence monitored_for_recurrence) do
      render_click(view, "advance", %{"type" => "Cookies"})
      assert render(view) =~ state
    end
  end

  test "ack is recorded and idempotent", %{conn: conn, dir: dir} do
    File.write!(Path.join(dir, "cookies.log"), "a\n")
    view = scan(conn, dir)
    render_click(view, "ack", %{"type" => "Cookies"})
    html = render(view)
    refute html =~ ">pending<"
    render_click(view, "ack", %{"type" => "Cookies"})
    assert render(view) =~ "Cookies"
  end

  test "advance and ack of unknown type do not crash", %{conn: conn, dir: dir} do
    File.write!(Path.join(dir, "cookies.log"), "a\n")
    view = scan(conn, dir)
    render_click(view, "advance", %{"type" => "Nope"})
    render_click(view, "ack", %{"type" => "Nope"})
    assert render(view) =~ "Cookies"
  end

  test "html and pdf reports generate save links without source path", %{conn: conn, dir: dir} do
    File.write!(Path.join(dir, "cookies.log"), "a\nb\n")
    view = scan(conn, dir)

    view |> element("button", "Generate HTML report") |> render_click()
    html = render(view)
    assert html =~ "Save dwb-monitoring-report.html"
    [_, encoded] = Regex.run(~r/data:text\/html;base64,([A-Za-z0-9+\/=]+)/, html)
    report = Base.decode64!(encoded)
    assert report =~ "Cookies"
    refute report =~ dir

    view |> element("button", "Generate PDF report") |> render_click()
    html = render(view)
    assert html =~ "Save dwb-monitoring-report.pdf"
    [_, encoded] = Regex.run(~r/data:application\/pdf;base64,([A-Za-z0-9+\/=]+)/, html)
    pdf = Base.decode64!(encoded)
    assert String.starts_with?(pdf, "%PDF-")
    refute pdf =~ dir
  end

  test "reports and dispatch before scan are safe", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")
    render_click(view, "report_html")
    assert render(view) =~ "Scan a folder first"
    render_click(view, "report_pdf")
    assert render(view) =~ "Scan a folder first"
    render_click(view, "simulate_dispatch")
    assert render(view) =~ "no alert"
  end

  test "simulate dispatch previews message without source", %{conn: conn, dir: dir} do
    File.write!(Path.join(dir, "cookies.log"), "a\nb\n")
    File.write!(Path.join(dir, "history.log"), "a\n")
    view = scan(conn, dir)
    view |> element("button", "Simulate SIEM dispatch") |> render_click()
    html = render(view)
    assert html =~ "SIEM dispatch simulation"
    assert html =~ "Cookies: critical"
    assert html =~ "Deliveries simulated: 2"
    [_, preview] = String.split(html, "dispatch-preview", parts: 2)
    refute preview =~ dir
  end

  test "bad paths and parent at root do not crash", %{conn: conn, dir: dir} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-dwb-monitoring")
    render_click(view, "parent")
    render_click(view, "navigate", %{"path" => Path.join(dir, "missing")})
    assert render(view) =~ "Cannot open the selected folder"
    render_click(view, "scan", %{"path" => "/etc"})
    assert render(view) =~ "Cannot open the selected folder"
  end
end
