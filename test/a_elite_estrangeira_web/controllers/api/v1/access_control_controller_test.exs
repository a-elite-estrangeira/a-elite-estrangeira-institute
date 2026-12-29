defmodule AEliteEstrangeiraWeb.Api.V1.AccessControlControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  alias AEliteEstrangeira.AccessControl

  @token "test-only-admin-token-0123456789abcdef"

  setup do
    previous = System.get_env("A_ELITE_ESTRANGEIRA_ADMIN_TOKEN")
    System.put_env("A_ELITE_ESTRANGEIRA_ADMIN_TOKEN", @token)

    on_exit(fn ->
      if previous do
        System.put_env("A_ELITE_ESTRANGEIRA_ADMIN_TOKEN", previous)
      else
        System.delete_env("A_ELITE_ESTRANGEIRA_ADMIN_TOKEN")
      end
    end)

    :ok
  end

  defp admin_conn(conn) do
    put_req_header(conn, "authorization", "Bearer " <> @token)
  end

  test "admin routes refuse unauthenticated requests", %{conn: conn} do
    conn = post(conn, "/api/v1/admin/access/ip-bans", %{"ip" => "203.0.113.200"})
    assert json_response(conn, 401) == %{"error" => "unauthorized"}
    refute AccessControl.ip_banned?({203, 0, 113, 200})
  end

  test "ban, enforcement on the api pipeline, and unban round trip", %{conn: conn} do
    ip = {203, 0, 113, :rand.uniform(250)}
    ip_string = ip |> :inet.ntoa() |> List.to_string()
    on_exit(fn -> AccessControl.unban_ip(ip) end)

    conn =
      conn
      |> admin_conn()
      |> post("/api/v1/admin/access/ip-bans", %{"ip" => ip_string, "ttl_seconds" => 300})

    body = json_response(conn, 201)
    assert body["status"] == "ip_banned"
    assert body["ttl_seconds"] == 300
    refute body["subject"] =~ ip_string
    assert AccessControl.ip_banned?(ip)

    banned_conn = %{build_conn() | remote_ip: ip} |> get("/api/v1/session/state")
    assert json_response(banned_conn, 403) == %{"error" => "forbidden"}

    conn =
      %{build_conn() | remote_ip: ip}
      |> admin_conn()
      |> post("/api/v1/admin/access/ip-unbans", %{"ip" => ip_string})

    assert json_response(conn, 200)["status"] == "ip_unbanned"
    refute AccessControl.ip_banned?(ip)

    allowed_conn = %{build_conn() | remote_ip: ip} |> get("/api/v1/session/state")
    assert %{"state" => _} = json_response(allowed_conn, 200)
  end

  test "loopback ban and invalid ttl are rejected with 422", %{conn: conn} do
    conn =
      conn
      |> admin_conn()
      |> post("/api/v1/admin/access/ip-bans", %{"ip" => "127.0.0.1"})

    assert json_response(conn, 422) == %{"error" => "loopback_not_bannable"}

    conn =
      build_conn()
      |> admin_conn()
      |> post("/api/v1/admin/access/ip-bans", %{
        "ip" => "203.0.113.201",
        "ttl_seconds" => 999_999
      })

    assert json_response(conn, 422) == %{"error" => "invalid_ttl_seconds"}
    refute AccessControl.ip_banned?({203, 0, 113, 201})
  end

  test "account ban, session revocation and version bump routes", %{conn: conn} do
    suffix = Integer.to_string(System.unique_integer([:positive]))
    account_id = "route-account-" <> suffix
    jti = "route-jti-" <> suffix
    on_exit(fn -> AccessControl.unban_account(account_id) end)

    conn =
      conn
      |> admin_conn()
      |> post("/api/v1/admin/access/account-bans", %{"account_id" => account_id})

    assert json_response(conn, 201)["status"] == "account_banned"
    assert AccessControl.account_banned?(account_id)

    conn =
      build_conn()
      |> admin_conn()
      |> delete("/api/v1/admin/access/account-bans", %{"account_id" => account_id})

    assert json_response(conn, 200)["status"] == "account_unbanned"
    refute AccessControl.account_banned?(account_id)

    conn =
      build_conn()
      |> admin_conn()
      |> post("/api/v1/admin/access/session-revocations", %{"jti" => jti})

    assert json_response(conn, 201)["status"] == "session_revoked"
    assert AccessControl.session_revoked?(jti)

    conn =
      build_conn()
      |> admin_conn()
      |> post("/api/v1/admin/access/account-session-revocations", %{
        "account_id" => account_id
      })

    body = json_response(conn, 200)
    assert body["status"] == "account_sessions_revoked"
    assert body["session_version"] == 1
    assert AccessControl.session_version_revoked?(account_id, 0)
  end

  test "security kpi endpoint declares its source", %{conn: conn} do
    previous = System.get_env("DATABASE_DISABLED")
    System.put_env("DATABASE_DISABLED", "1")

    on_exit(fn ->
      if previous do
        System.put_env("DATABASE_DISABLED", previous)
      else
        System.delete_env("DATABASE_DISABLED")
      end
    end)

    conn = get(conn, "/api/v1/admin/access/security-kpi")
    assert json_response(conn, 401) == %{"error" => "unauthorized"}

    AccessControl.record_kpi("copy_denied", enabled: false)
    before = AccessControl.security_kpi()

    conn =
      build_conn()
      |> admin_conn()
      |> get("/api/v1/admin/access/security-kpi")

    body = json_response(conn, 200)
    assert body["kpi_source"] == "memory"
    assert body["member_grant_ttl_seconds"] == 420
    assert map_size(body["kpi"]) == 10
    assert body["kpi"]["copy_denied"] >= before["copy_denied"]
    assert body["kpi"]["admin_block"] >= before["admin_block"]
    assert body["kpi"]["grant_expired"] >= before["grant_expired"]
  end
end
