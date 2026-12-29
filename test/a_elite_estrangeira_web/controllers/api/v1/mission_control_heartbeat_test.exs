defmodule AEliteEstrangeiraWeb.Api.V1.MissionControlHeartbeatTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  test "heartbeat moves through the backend with no surface open", %{conn: conn} do
    body =
      conn
      |> get("/api/v1/mission-control")
      |> json_response(200)

    assert body["surface_open"] == false
    assert body["heartbeat"]["marker"] == "[CONTINUE]"
    assert body["heartbeat"]["allowed"] == "read_only"
    assert "heartbeat_run_ring" in body["actions"]

    before_cycles = body["heartbeat"]["cycles"]

    body =
      build_conn()
      |> post("/api/v1/mission-control/actions", %{"action" => "heartbeat_tick"})
      |> json_response(202)

    assert body["heartbeat"]["cycles"] == before_cycles + 1
    assert body["heartbeat"]["last_report"]["ok"] == true
    assert body["heartbeat"]["message"] =~ "Mission heartbeat piston report"
    assert body["heartbeat"]["message"] =~ "Known:"
    assert body["heartbeat"]["delivery"]["state"] == "awaiting_surface"
    assert body["heartbeat"]["delivery"]["pending_seq"] == body["heartbeat"]["message_seq"]

    body =
      build_conn()
      |> post("/api/v1/mission-control/actions", %{"action" => "heartbeat_run_ring"})
      |> json_response(202)

    assert body["heartbeat"]["piston"] == 0
    assert body["heartbeat"]["ring"] >= 1
    assert body["heartbeat"]["message"] =~ "arms together"
    assert body["heartbeat"]["message"] =~ "disseminate_tabs"

    body =
      build_conn()
      |> post("/api/v1/mission-control/actions", %{"action" => "heartbeat_stop"})
      |> json_response(202)

    assert body["heartbeat"]["running"] == false
  end
end
