defmodule AEliteEstrangeiraWeb.Api.SurfaceEventControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  test "rejects steps outside the surface allowlist", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "shell", "command" => "whoami"}]
      })

    assert %{"ok" => false, "error" => "surface action not allowed"} =
             json_response(conn, 422)
  end

  test "rejects path traversal in rename names", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [
          %{"action" => "open_folder", "folder" => "Downloads"},
          %{"action" => "rename", "from" => "../secret.txt", "to" => "x.txt"}
        ]
      })

    assert %{"ok" => false, "error" => error} = json_response(conn, 422)
    assert error =~ "not allowed"
  end

  test "rejects folders outside the allowlist", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "open_folder", "folder" => "System32"}]
      })

    assert %{"ok" => false} = json_response(conn, 422)
  end
end
