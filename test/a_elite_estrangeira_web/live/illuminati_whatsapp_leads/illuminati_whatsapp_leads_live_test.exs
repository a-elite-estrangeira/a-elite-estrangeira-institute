defmodule AEliteEstrangeiraWeb.IlluminatiWhatsappLeadsLiveTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  setup do
    path =
      Path.join(
        System.tmp_dir!(),
        "elite-whatsapp-live-#{:erlang.unique_integer([:positive])}.json"
      )

    Application.put_env(:a_elite_estrangeira, :whatsapp_state_path, path)

    on_exit(fn ->
      Application.put_env(:a_elite_estrangeira, :whatsapp_state_path, nil)
      File.rm(path)
    end)

    {:ok, state_path: path}
  end

  test "renders simulation workspace with preview", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/illuminati-whatsapp-leads")
    refute html =~ "<h1>Illuminati WhatsApp Leads</h1>"
    refute html =~ "No real account is connected"
    assert html =~ "Security Alerts"
    assert html =~ "Incident Response"
    assert html =~ "SIEM dispatcher simulation"
    assert html =~ "Cookies: critical"
  end

  test "toggle automation and add user and simulate", %{conn: conn} do
    {:ok, view, _html} = live(conn, ~p"/illuminati-whatsapp-leads")

    view |> element("button", "Toggle automation Security Alerts") |> render_click()
    assert has_element?(view, "li", "automation off")

    view
    |> form("form[phx-submit=add_user]", %{name: "Operator Four"})
    |> render_submit()

    assert has_element?(view, "li", "Operator Four")

    view |> element("button", "Simulate dispatch") |> render_click()
    assert has_element?(view, "#siem-preview", "Deliveries simulated:")
  end

  test "api overview and preview", %{conn: conn} do
    conn = get(conn, "/api/v1/whatsapp")
    body = json_response(conn, 200)
    assert body["mode"] == "simulation"
    assert body["connected"] == false
    assert length(body["users"]) == 3

    conn =
      post(build_conn(), "/api/v1/whatsapp/preview", %{
        "detection" => [
          %{
            "type" => "Cookies",
            "severity" => "critical",
            "files" => 2,
            "lines" => 9,
            "state" => "observed",
            "path" => "secret/x.log"
          }
        ]
      })

    body = json_response(conn, 200)
    assert body["message"] =~ "Cookies: critical"
    refute body["message"] =~ "secret"
    assert body["deliveries"] != []
  end

  test "users and automation survive a reload and reach the api", %{conn: conn, state_path: path} do
    {:ok, view, html} = live(conn, ~p"/illuminati-whatsapp-leads")
    refute html =~ "stored in a local file"
    body = build_conn() |> get("/api/v1/whatsapp") |> json_response(200)
    assert body["storage"] == "local_file"
    assert body["connected"] == false

    view
    |> form("form[phx-submit=add_user]", %{name: "Operator Four"})
    |> render_submit()

    view |> element("button", "Toggle automation Security Alerts") |> render_click()
    assert File.exists?(path)

    {:ok, reloaded, _html} = live(build_conn(), ~p"/illuminati-whatsapp-leads")
    assert has_element?(reloaded, "li", "Operator Four")
    assert has_element?(reloaded, "li", "Security Alerts - 3 members - automation off")

    body = json_response(get(build_conn(), "/api/v1/whatsapp"), 200)
    assert body["storage"] == "local_file"
    assert length(body["users"]) == 4
    assert Enum.any?(body["users"], &(&1["name"] == "Operator Four"))
    assert hd(body["channels"])["automation"] == false
    refute inspect(body) =~ ~r/\+\d{10,}/
  end

  test "backend actions add user, toggle automation and simulate", %{conn: conn} do
    body =
      conn
      |> post("/api/v1/whatsapp/actions", %{"action" => "add_user", "name" => "Backend Four"})
      |> json_response(200)

    assert Enum.any?(body["overview"]["users"], &(&1["name"] == "Backend Four"))

    body =
      build_conn()
      |> post("/api/v1/whatsapp/actions", %{
        "action" => "toggle_automation",
        "kind" => "channels",
        "id" => "channel-alerts"
      })
      |> json_response(200)

    channel = Enum.find(body["overview"]["channels"], &(&1["id"] == "channel-alerts"))
    assert channel["automation"] == false

    body =
      build_conn()
      |> post("/api/v1/whatsapp/actions", %{"action" => "simulate"})
      |> json_response(200)

    assert body["preview"]["message"] =~ "Cookies: critical"
  end
end
