defmodule AEliteEstrangeira.AccessControlTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.AccessControl

  defp unique_ip do
    {203, 0, 113, :rand.uniform(250)}
  end

  defp unique_id(prefix),
    do: prefix <> "-" <> Integer.to_string(System.unique_integer([:positive]))

  test "ip ban is enforced, hashed at rest, and lifted by unban" do
    ip = unique_ip()
    ip_string = ip |> :inet.ntoa() |> List.to_string()

    assert {:ok, %{subject: subject, ttl_ms: 60_000}} = AccessControl.ban_ip(ip, 60_000)
    assert byte_size(subject) == 16
    refute subject =~ ip_string
    assert AccessControl.ip_banned?(ip)
    assert AccessControl.ip_banned?(ip_string)

    cache = :"#{AEliteEstrangeira.EtsRegistry}.cache"

    for {key, _value, _expires} <- :ets.tab2list(cache) do
      refute to_string(key) =~ ip_string
    end

    assert {:ok, %{subject: ^subject}} = AccessControl.unban_ip(ip_string)
    refute AccessControl.ip_banned?(ip)
    assert {:ok, _} = AccessControl.unban_ip(ip)
  end

  test "loopback and unspecified addresses can never be banned" do
    assert {:error, :loopback_not_bannable} = AccessControl.ban_ip({127, 0, 0, 1})
    assert {:error, :loopback_not_bannable} = AccessControl.ban_ip("127.5.0.9")
    assert {:error, :loopback_not_bannable} = AccessControl.ban_ip({0, 0, 0, 0, 0, 0, 0, 1})
    assert {:error, :loopback_not_bannable} =
             AccessControl.ban_ip({0, 0, 0, 0, 0, 0xFFFF, 0x7F00, 0x0001})

    assert {:error, :loopback_not_bannable} = AccessControl.ban_ip({0, 0, 0, 0})
    refute AccessControl.ip_banned?({127, 0, 0, 1})
    assert {:error, :invalid_ip} = AccessControl.ban_ip("not-an-ip")
    assert {:error, :invalid_ip} = AccessControl.ban_ip(nil)
  end

  test "ip ban expires with its ttl and ttl is clamped to 24 hours" do
    ip = unique_ip()
    assert {:ok, %{ttl_ms: 86_400_000}} = AccessControl.ban_ip(ip, 999_999_999)
    assert {:ok, _} = AccessControl.unban_ip(ip)

    assert {:ok, _} = AccessControl.ban_ip(ip, 20)
    assert AccessControl.ip_banned?(ip)
    Process.sleep(60)
    refute AccessControl.ip_banned?(ip)
  end

  test "account ban and unban work for binary and integer identifiers" do
    account_id = unique_id("account")

    refute AccessControl.account_banned?(account_id)
    assert {:ok, %{subject: subject}} = AccessControl.ban_account(account_id, 60_000)
    refute subject =~ account_id
    assert AccessControl.account_banned?(account_id)
    assert {:ok, _} = AccessControl.unban_account(account_id)
    refute AccessControl.account_banned?(account_id)

    numeric = System.unique_integer([:positive])
    assert {:ok, _} = AccessControl.ban_account(numeric, 60_000)
    assert AccessControl.account_banned?(numeric)
    assert AccessControl.account_banned?(Integer.to_string(numeric))
    assert {:ok, _} = AccessControl.unban_account(numeric)

    assert {:error, :invalid_identifier} = AccessControl.ban_account("")
    assert {:error, :invalid_identifier} = AccessControl.ban_account(nil)
    refute AccessControl.account_banned?(nil)
  end

  test "session jti revocation is enforced until expiry" do
    jti = unique_id("jti")

    refute AccessControl.session_revoked?(jti)
    assert {:ok, %{ttl_ms: 86_400_000}} = AccessControl.revoke_session(jti)
    assert AccessControl.session_revoked?(jti)
    refute AccessControl.session_revoked?(unique_id("jti"))
    refute AccessControl.session_revoked?(nil)
  end

  test "account session version bump revokes older and unstamped sessions" do
    account_id = unique_id("versioned")

    assert AccessControl.account_session_version(account_id) == 0
    refute AccessControl.session_version_revoked?(account_id, nil)
    refute AccessControl.session_version_revoked?(account_id, 0)

    assert {:ok, %{session_version: 1}} = AccessControl.revoke_account_sessions(account_id)
    assert AccessControl.session_version_revoked?(account_id, nil)
    assert AccessControl.session_version_revoked?(account_id, 0)
    refute AccessControl.session_version_revoked?(account_id, 1)
    refute AccessControl.session_version_revoked?(account_id, 2)

    assert {:ok, %{session_version: 2}} = AccessControl.revoke_account_sessions(account_id)
    assert AccessControl.session_version_revoked?(account_id, 1)
    refute AccessControl.session_version_revoked?(account_id, 2)
  end
end
