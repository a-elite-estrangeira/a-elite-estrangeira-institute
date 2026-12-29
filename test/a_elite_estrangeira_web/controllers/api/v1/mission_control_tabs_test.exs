defmodule AEliteEstrangeiraWeb.Api.V1.MissionControlTabsTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  import Phoenix.LiveViewTest

  test "tab actions converge on one core, cap at four external plus one internal, ping-pong", %{
    conn: conn
  } do
    {:ok, view, html} = live(conn, ~p"/illuminati-mission-control")
    assert html =~ ~s(data-mission-core="mission")
    assert html =~ "external-1:external:1"
    assert html =~ "internal:internal:1"

    for slot <- 2..4 do
      body =
        build_conn()
        |> post("/api/v1/mission-control/actions", %{
          "action" => "open_tab",
          "tab" => "external-#{slot}",
          "kind" => "external",
          "url" => "https://muse.ai"
        })
        |> json_response(202)

      assert body["result"]["slot"] == slot
      assert body["result"]["core"] == "mission"
      assert body["result"]["session"] == "mission-core"
    end

    body =
      build_conn()
      |> post("/api/v1/mission-control/actions", %{
        "action" => "open_tab",
        "tab" => "external-5",
        "kind" => "external"
      })
      |> json_response(422)

    assert body["error"] == "kind_full"

    body =
      build_conn()
      |> post("/api/v1/mission-control/actions", %{
        "action" => "open_tab",
        "tab" => "external-9",
        "kind" => "external",
        "session" => "another-account"
      })
      |> json_response(422)

    assert body["error"] == "session_mismatch"

    text = "ping-#{System.unique_integer([:positive])}"

    body =
      build_conn()
      |> post("/api/v1/mission-control/actions", %{
        "action" => "ping_pong",
        "from" => "external-1",
        "to" => "internal",
        "text" => text,
        "rounds" => 2
      })
      |> json_response(202)

    assert body["delivery"] == "pushed_to_surface"
    assert length(body["result"]["hops"]) == 4

    assert Enum.map(body["result"]["hops"], &{&1["from"], &1["to"]}) == [
             {"external-1", "internal"},
             {"internal", "external-1"},
             {"external-1", "internal"},
             {"internal", "external-1"}
           ]

    assert_push_event(view, "monitor_send", %{text: ^text, tab: "internal"})
    assert_push_event(view, "monitor_send", %{text: ^text, tab: "external-1"})

    body =
      build_conn()
      |> get("/api/v1/mission-control?width=1920&height=1080")
      |> json_response(200)

    assert body["tabs"]["core"] == "mission"
    assert length(body["tabs"]["tabs"]) == 5
    assert length(body["tabs"]["layout"]) == 5
    assert length(body["tabs"]["dance"]["tabs"]) == 5
    assert "ping_pong" in body["actions"]

    for slot <- 2..4 do
      build_conn()
      |> post("/api/v1/mission-control/actions", %{
        "action" => "close_tab",
        "tab" => "external-#{slot}"
      })
      |> json_response(202)
    end
  end
end
