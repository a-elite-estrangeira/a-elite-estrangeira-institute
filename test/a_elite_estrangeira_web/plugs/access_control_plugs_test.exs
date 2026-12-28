defmodule AEliteEstrangeiraWeb.Plugs.AccessControlPlugsTest do
  use ExUnit.Case, async: false

  import Plug.Conn
  import Plug.Test

  alias AEliteEstrangeira.AccessControl
  alias AEliteEstrangeiraWeb.Plugs.{AccessGuard, AdminAuth}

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

  defp unique_id(prefix),
    do: prefix <> "-" <> Integer.to_string(System.unique_integer([:positive]))

  describe "AdminAuth" do
    test "missing or wrong bearer token is refused, correct token passes" do
      conn = AdminAuth.call(conn(:post, "/api/v1/admin/access/ip-bans"), [])
      assert conn.halted
      assert conn.status == 401

      conn =
        conn(:post, "/api/v1/admin/access/ip-bans")
        |> put_req_header("authorization", "Bearer wrong-token-wrong-token-wrong")
        |> AdminAuth.call([])

      assert conn.halted
      assert conn.status == 401

      conn =
        conn(:post, "/api/v1/admin/access/ip-bans")
        |> put_req_header("authorization", "Bearer " <> @token)
        |> AdminAuth.call([])

      refute conn.halted
      assert conn.assigns.admin_authenticated
    end

    test "unset or short env token fails closed with 503" do
      System.delete_env("A_ELITE_ESTRANGEIRA_ADMIN_TOKEN")

      conn =
        conn(:post, "/api/v1/admin/access/ip-bans")
        |> put_req_header("authorization", "Bearer " <> @token)
        |> AdminAuth.call([])

      assert conn.halted
      assert conn.status == 503

      System.put_env("A_ELITE_ESTRANGEIRA_ADMIN_TOKEN", "short")

      conn =
        conn(:post, "/api/v1/admin/access/ip-bans")
        |> put_req_header("authorization", "Bearer short")
        |> AdminAuth.call([])

      assert conn.halted
      assert conn.status == 503
    end
  end

  describe "AccessGuard" do
    test "banned remote_ip is refused; forwarded headers are ignored" do
      banned_ip = {198, 51, 100, :rand.uniform(250)}
      assert {:ok, _} = AccessControl.ban_ip(banned_ip, 60_000)
      on_exit(fn -> AccessControl.unban_ip(banned_ip) end)

      conn =
        %{conn(:get, "/") | remote_ip: banned_ip}
        |> AccessGuard.call(AccessGuard.init(format: :json))

      assert conn.halted
      assert conn.status == 403

      banned_string = banned_ip |> :inet.ntoa() |> List.to_string()

      conn =
        %{conn(:get, "/") | remote_ip: {192, 0, 2, 10}}
        |> put_req_header("x-forwarded-for", banned_string)
        |> AccessGuard.call(AccessGuard.init(format: :json))

      refute conn.halted

      conn =
        %{conn(:get, "/") | remote_ip: {127, 0, 0, 1}}
        |> AccessGuard.call(AccessGuard.init(format: :html))

      refute conn.halted
    end

    test "banned account in session is refused and session dropped" do
      account_id = unique_id("guard-account")
      assert {:ok, _} = AccessControl.ban_account(account_id, 60_000)
      on_exit(fn -> AccessControl.unban_account(account_id) end)

      conn =
        conn(:get, "/")
        |> init_test_session(%{"account_id" => account_id})
        |> AccessGuard.call(AccessGuard.init(format: :json))

      assert conn.halted
      assert conn.status == 403
      assert conn.private.plug_session_info == :drop
    end

    test "revoked jti and stale session version are refused" do
      jti = unique_id("guard-jti")
      assert {:ok, _} = AccessControl.revoke_session(jti, 60_000)

      conn =
        conn(:get, "/")
        |> init_test_session(%{"session_jti" => jti})
        |> AccessGuard.call(AccessGuard.init(format: :json))

      assert conn.halted
      assert conn.status == 403

      account_id = unique_id("guard-versioned")
      assert {:ok, %{session_version: 1}} = AccessControl.revoke_account_sessions(account_id)

      stale =
        conn(:get, "/")
        |> init_test_session(%{"account_id" => account_id, "session_version" => 0})
        |> AccessGuard.call(AccessGuard.init(format: :json))

      assert stale.halted
      assert stale.status == 403

      fresh =
        conn(:get, "/")
        |> init_test_session(%{"account_id" => account_id, "session_version" => 1})
        |> AccessGuard.call(AccessGuard.init(format: :json))

      refute fresh.halted
    end

    test "locked and paused client screens expose no data" do
      account_id = unique_id("guard-locked")
      assert {:ok, _} = AccessControl.lock_screen(account_id, 60_000)
      on_exit(fn -> AccessControl.unlock_screen(account_id) end)

      conn =
        conn(:get, "/illuminati-dwb-monitoring")
        |> init_test_session(%{"account_id" => account_id})
        |> AccessGuard.call(AccessGuard.init(format: :html))

      assert conn.halted
      assert conn.status == 423
      assert conn.resp_body == "Screen locked"

      assert {:ok, _} = AccessControl.unlock_screen(account_id)
      assert {:ok, _} = AccessControl.pause_account(account_id, 60_000)
      on_exit(fn -> AccessControl.resume_account(account_id) end)

      paused =
        conn(:get, "/api/v1/dwb-monitoring")
        |> init_test_session(%{"account_id" => account_id})
        |> AccessGuard.call(AccessGuard.init(format: :json))

      assert paused.halted
      assert paused.status == 423
      assert paused.resp_body =~ "session_paused"
    end

    test "anonymous session without account identifiers passes" do
      conn =
        conn(:get, "/")
        |> init_test_session(%{})
        |> AccessGuard.call(AccessGuard.init(format: :json))

      refute conn.halted
    end
  end
end
