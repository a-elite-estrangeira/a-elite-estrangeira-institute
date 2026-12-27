defmodule AEliteEstrangeiraWeb.UnknownRouteTest do
  use AEliteEstrangeiraWeb.ConnCase, async: true

  test "path traversal returns 404", %{conn: conn} do
    conn = get(conn, "/..%2f..%2fconfig%2fconfig")
    assert conn.status == 404
  end

  test "unknown page returns 404", %{conn: conn} do
    conn = get(conn, "/nao-existe-esta-pagina")
    assert conn.status == 404
  end

  test "api responses are not stored", %{conn: conn} do
    conn = get(conn, "/api/v1/session/state")
    assert get_resp_header(conn, "cache-control") == ["no-store"]
  end
end
