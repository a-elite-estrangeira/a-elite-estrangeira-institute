defmodule AEliteEstrangeiraWeb.Api.V1.AdminRolesControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: true

  test "local installer is deterministically owner admin with every role declared", %{conn: conn} do
    conn = %{conn | remote_ip: {127, 0, 0, 1}} |> get("/api/v1/admin-roles")
    body = json_response(conn, 200)

    assert body["current_role"] == "owner_admin"
    assert body["deterministic"] == true
    assert body["basis"] == "installer_local"

    assert body["can_view_admin_panel"] == true

    assert Enum.map(body["roles"], & &1["id"]) ==
             ~w(owner_admin operator analyst auditor client exterior)

    assert Enum.all?(body["roles"], &(is_list(&1["capabilities"]) and &1["capabilities"] != []))
  end

  test "non-local caller is exterior and receives no role data", %{conn: conn} do
    conn = %{conn | remote_ip: {192, 0, 2, 10}} |> get("/api/v1/admin-roles")
    body = json_response(conn, 200)
    assert body["current_role"] == "exterior"
    assert body["can_view_admin_panel"] == false
    assert body["roles"] == []
    assert body["panels"]["admin"] == nil
    assert body["panels"]["exterior"]["title"] == "Exterior"
    assert body["panels"]["client"]["title"] == "Client"
  end
end
