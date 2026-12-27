defmodule AEliteEstrangeiraWeb.IlluminatiWhatsappLeadsLiveTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  test "renders simulation workspace with preview", %{conn: conn} do
    {:ok, _view, html} = live(conn, ~p"/illuminati-whatsapp-leads")
    assert html =~ "Illuminati WhatsApp Leads"
    assert html =~ "No real account is connected"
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
          %{"type" => "Cookies", "severity" => "critical", "files" => 2, "lines" => 9, "state" => "observed", "path" => "secret/x.log"}
        ]
      })

    body = json_response(conn, 200)
    assert body["message"] =~ "Cookies: critical"
    refute body["message"] =~ "secret"
    assert body["deliveries"] != []
  end
end
