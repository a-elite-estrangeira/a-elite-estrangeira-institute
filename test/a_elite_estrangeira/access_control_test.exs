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

  test "member grant is capped at seven minutes and expires" do
    account_id = unique_id("grant")
    assert AccessControl.member_grant_ttl_ms() == 420_000

    assert {:ok, %{ttl_ms: 420_000}} =
             AccessControl.issue_member_grant(account_id, 999_999_999)

    assert AccessControl.member_grant_active?(account_id)

    short = unique_id("grant-short")
    assert {:ok, _} = AccessControl.issue_member_grant(short, 20)
    assert AccessControl.member_grant_active?(short)
    Process.sleep(40)
    refute AccessControl.member_grant_active?(short)
  end

  test "screen lock pause resume and security kpi" do
    account_id = unique_id("locked")
    before = AccessControl.security_kpi()
    assert AccessControl.access_state(account_id) == :active
    assert {:ok, _} = AccessControl.lock_screen(account_id, 60_000)
    assert AccessControl.access_state(account_id) == :locked
    assert {:ok, _} = AccessControl.unlock_screen(account_id)
    assert {:ok, _} = AccessControl.pause_account(account_id, 60_000)
    assert AccessControl.access_state(account_id) == :paused
    assert {:ok, _} = AccessControl.resume_account(account_id)
    assert AccessControl.access_state(account_id) == :active
    AccessControl.record_kpi("copy_denied")
    after_kpi = AccessControl.security_kpi()
    assert after_kpi["screen_locked"] == before["screen_locked"] + 1
    assert after_kpi["session_paused"] == before["session_paused"] + 1
    assert after_kpi["copy_denied"] == before["copy_denied"] + 1
  end

  test "kpi payload carries hash and surface only, never the account" do
    account_id = unique_id("kpi-member")

    payload =
      AccessControl.security_kpi_payload("screen_locked",
        account_id: account_id,
        surface: "dwb_monitoring"
      )

    assert payload.kind == "record"
    assert payload.event_type == "screen_locked"
    assert payload.member_ref_hash =~ ~r/^[a-f0-9]{64}$/
    assert payload.surface == "dwb_monitoring"
    refute inspect(payload) =~ account_id

    anonymous = AccessControl.security_kpi_payload("copy_denied")
    assert anonymous.member_ref_hash == nil
    assert anonymous.surface == nil

    invalid =
      AccessControl.security_kpi_payload("copy_denied", surface: "Bad Surface!")

    assert invalid.surface == nil
  end

  test "record_kpi persists through the operator and survives its failure" do
    parent = self()
    before = AccessControl.security_kpi()

    assert :ok =
             AccessControl.record_kpi("admin_block",
               account_id: unique_id("kpi-admin"),
               surface: "mission_control",
               enabled: true,
               sync: true,
               runner: fn command, payload, _timeout ->
                 send(parent, {:kpi_record, command, payload})
                 {:ok, %{"ok" => true}}
               end
             )

    assert_received {:kpi_record, "security_kpi_event", payload}
    assert payload.event_type == "admin_block"
    assert payload.member_ref_hash =~ ~r/^[a-f0-9]{64}$/

    assert AccessControl.security_kpi()["admin_block"] ==
             before["admin_block"] + 1

    assert :ok =
             AccessControl.record_kpi("grant_expired",
               enabled: true,
               sync: true,
               runner: fn _, _, _ -> raise "database down" end
             )

    assert AccessControl.security_kpi()["grant_expired"] ==
             before["grant_expired"] + 1

    assert :ok =
             AccessControl.record_kpi("grant_expired",
               enabled: false,
               sync: true,
               runner: fn _, _, _ -> raise "must not run" end
             )

    assert :ok =
             AccessControl.record_kpi("unknown_event",
               enabled: true,
               sync: true,
               runner: fn _, _, _ -> raise "must not run" end
             )
  end

  test "persisted kpi counts merge defaults and report failure" do
    assert {:ok, counts} =
             AccessControl.security_kpi_persisted(
               enabled: true,
               runner: fn command, payload, _timeout ->
                 assert command == "security_kpi_event"
                 assert payload == %{kind: "counts"}
                 {:ok, %{"ok" => true, "counts" => %{"copy_denied" => 3}}}
               end
             )

    assert counts["copy_denied"] == 3
    assert counts["screen_locked"] == 0
    assert map_size(counts) == 10

    assert {:error, "down"} =
             AccessControl.security_kpi_persisted(
               enabled: true,
               runner: fn _, _, _ -> {:error, "down"} end
             )

    assert {:error, :database_not_configured} =
             AccessControl.security_kpi_persisted(enabled: false)
  end

  test "kpi report reads the database and falls back to memory declared" do
    AccessControl.record_kpi("copy_denied", enabled: false)
    memory = AccessControl.security_kpi()

    report =
      AccessControl.security_kpi_report(
        enabled: true,
        runner: fn _, _, _ ->
          {:ok,
           %{
             "ok" => true,
             "counts" => %{"copy_denied" => memory["copy_denied"] + 5, "admin_block" => 2}
           }}
        end
      )

    assert report.source == "database"
    assert report.kpi["copy_denied"] == memory["copy_denied"] + 5
    assert report.kpi["admin_block"] == max(2, memory["admin_block"])

    fallback =
      AccessControl.security_kpi_report(
        enabled: true,
        runner: fn _, _, _ -> {:error, "down"} end
      )

    assert fallback.source == "memory"
    assert fallback.kpi == AccessControl.security_kpi()
  end

  test "admin block and grant expiry emit their kpi events" do
    before = AccessControl.security_kpi()
    account_id = unique_id("admin-blocked")
    assert {:ok, _} = AccessControl.ban_account(account_id, 60_000)
    assert AccessControl.security_kpi()["admin_block"] == before["admin_block"] + 1

    short = unique_id("grant-expiring")
    assert {:ok, _} = AccessControl.issue_member_grant(short, 20)
    Process.sleep(120)
    assert AccessControl.security_kpi()["grant_expired"] >= before["grant_expired"] + 1
  end

  test "grant expiry emits once across reissue and survives a zero ttl" do
    renewed = unique_id("grant-renewed")
    assert {:ok, _} = AccessControl.issue_member_grant(renewed, 30)
    assert {:ok, _} = AccessControl.issue_member_grant(renewed, 60_000)
    before = AccessControl.security_kpi()
    Process.sleep(100)
    assert AccessControl.member_grant_active?(renewed)
    assert AccessControl.security_kpi()["grant_expired"] == before["grant_expired"]

    downgraded = unique_id("grant-downgraded")
    assert {:ok, _} = AccessControl.issue_member_grant(downgraded, 120)
    assert {:ok, _} = AccessControl.issue_member_grant(downgraded, 20)
    before = AccessControl.security_kpi()
    Process.sleep(220)
    refute AccessControl.member_grant_active?(downgraded)
    assert AccessControl.security_kpi()["grant_expired"] == before["grant_expired"] + 1

    zero = unique_id("grant-zero")
    assert {:ok, %{ttl_ms: 1}} = AccessControl.issue_member_grant(zero, 0)
    before = AccessControl.security_kpi()
    Process.sleep(100)
    assert AccessControl.security_kpi()["grant_expired"] == before["grant_expired"] + 1
  end
end
