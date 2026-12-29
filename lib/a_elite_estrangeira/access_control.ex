defmodule AEliteEstrangeira.AccessControl do
  @moduledoc false

  require Logger

  alias AEliteEstrangeira.{Alerts, EtsRegistry, OperatorCommand}

  @registry EtsRegistry
  @default_ttl_ms 3_600_000
  @revoke_ttl_ms 86_400_000
  @max_ttl_ms 86_400_000
  @audit_dedupe_ttl_ms 60_000
  @member_grant_ttl_ms 420_000
  @max_identifier_bytes 256
  @kpi_record_timeout_ms 15_000
  @kpi_events ~w(grant_issued grant_expired screen_locked screen_unlocked
                 session_paused session_resumed copy_denied
                 export_gate_denied export_gate_approved admin_block)

  @type result :: {:ok, map()} | {:error, atom()}

  @spec ban_ip(tuple() | binary(), integer() | nil) :: result()
  def ban_ip(ip, ttl_ms \\ nil) do
    with {:ok, tuple} <- normalize_ip(ip),
         :ok <- reject_unbannable(tuple) do
      put_entry("ip", ip_string(tuple), ttl_ms, "ip_ban")
    end
  end

  @spec ip_banned?(tuple() | binary()) :: boolean()
  def ip_banned?(ip) do
    case normalize_ip(ip) do
      {:ok, tuple} ->
        if loopback?(tuple) or unspecified?(tuple) do
          false
        else
          entry_present?("ip", ip_string(tuple))
        end

      {:error, _} ->
        false
    end
  end

  @spec unban_ip(tuple() | binary()) :: result()
  def unban_ip(ip) do
    with {:ok, tuple} <- normalize_ip(ip) do
      delete_entry("ip", ip_string(tuple), "ip_unban")
    end
  end

  @spec ban_account(binary() | integer(), integer() | nil) :: result()
  def ban_account(account_id, ttl_ms \\ nil) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      result = put_entry("account", identifier, ttl_ms, "account_ban")
      if match?({:ok, _}, result), do: record_kpi("admin_block", account_id: identifier)
      result
    end
  end

  @spec account_banned?(term()) :: boolean()
  def account_banned?(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> entry_present?("account", identifier)
      {:error, _} -> false
    end
  end

  @spec unban_account(binary() | integer()) :: result()
  def unban_account(account_id) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      delete_entry("account", identifier, "account_unban")
    end
  end

  @spec revoke_session(binary(), integer() | nil) :: result()
  def revoke_session(jti, ttl_ms \\ nil) do
    with {:ok, identifier} <- normalize_identifier(jti) do
      put_entry("jti", identifier, ttl_ms || @revoke_ttl_ms, "session_revoke")
    end
  end

  @spec session_revoked?(term()) :: boolean()
  def session_revoked?(jti) do
    case normalize_identifier(jti) do
      {:ok, identifier} -> entry_present?("jti", identifier)
      {:error, _} -> false
    end
  end

  @spec revoke_account_sessions(binary() | integer()) :: result()
  def revoke_account_sessions(account_id) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      ref = subject_ref("account", identifier)

      case EtsRegistry.incr(@registry, version_key(identifier)) do
        {:ok, version} ->
          audit("account_session_revoke", ref, "ok")
          {:ok, %{subject: ref, session_version: version}}

        {:error, reason} ->
          audit("account_session_revoke", ref, "error")
          {:error, reason}
      end
    end
  end

  @spec account_session_version(term()) :: non_neg_integer()
  def account_session_version(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> EtsRegistry.count(@registry, version_key(identifier))
      {:error, _} -> 0
    end
  end

  @spec session_version_revoked?(term(), term()) :: boolean()
  def session_version_revoked?(account_id, version) do
    current = account_session_version(account_id)

    cond do
      current == 0 -> false
      is_integer(version) and version >= current -> false
      true -> true
    end
  end

  def member_grant_ttl_ms, do: @member_grant_ttl_ms

  @spec issue_member_grant(binary() | integer(), integer() | nil) :: result()
  def issue_member_grant(account_id, ttl_ms \\ nil) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      ttl = grant_ttl(ttl_ms)
      result = put_entry("grant", identifier, ttl, "member_grant")

      if match?({:ok, _}, result) do
        record_kpi("grant_issued", account_id: identifier)

        case EtsRegistry.incr(@registry, grant_generation_key(identifier)) do
          {:ok, generation} -> schedule_grant_expiry(identifier, ttl, generation)
          {:error, _reason} -> :ok
        end
      end

      result
    end
  end

  @spec member_grant_active?(term()) :: boolean()
  def member_grant_active?(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> entry_present?("grant", identifier)
      {:error, _} -> false
    end
  end

  @spec lock_screen(binary() | integer(), integer() | nil) :: result()
  def lock_screen(account_id, ttl_ms \\ nil) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      result = put_entry("screen_lock", identifier, ttl_ms, "screen_lock")
      if match?({:ok, _}, result), do: record_kpi("screen_locked", account_id: identifier)
      result
    end
  end

  @spec unlock_screen(binary() | integer()) :: result()
  def unlock_screen(account_id) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      result = delete_entry("screen_lock", identifier, "screen_unlock")
      if match?({:ok, _}, result), do: record_kpi("screen_unlocked", account_id: identifier)
      result
    end
  end

  @spec screen_locked?(term()) :: boolean()
  def screen_locked?(account_id), do: state_present?("screen_lock", account_id)

  @spec pause_account(binary() | integer(), integer() | nil) :: result()
  def pause_account(account_id, ttl_ms \\ nil) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      result = put_entry("pause", identifier, ttl_ms, "session_pause")
      if match?({:ok, _}, result), do: record_kpi("session_paused", account_id: identifier)
      result
    end
  end

  @spec resume_account(binary() | integer()) :: result()
  def resume_account(account_id) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      result = delete_entry("pause", identifier, "session_resume")
      if match?({:ok, _}, result), do: record_kpi("session_resumed", account_id: identifier)
      result
    end
  end

  @spec account_paused?(term()) :: boolean()
  def account_paused?(account_id), do: state_present?("pause", account_id)

  @spec access_state(term()) :: :locked | :paused | :active
  def access_state(account_id) do
    cond do
      screen_locked?(account_id) -> :locked
      account_paused?(account_id) -> :paused
      true -> :active
    end
  end

  @spec record_kpi(binary(), keyword()) :: :ok
  def record_kpi(event, opts \\ [])

  def record_kpi(event, opts) when event in @kpi_events do
    EtsRegistry.incr(@registry, "ac:kpi:" <> event)
    persist_kpi(event, opts)
    :ok
  end

  def record_kpi(_event, _opts), do: :ok

  @spec security_kpi() :: map()
  def security_kpi do
    Map.new(@kpi_events, fn event ->
      {event, EtsRegistry.count(@registry, "ac:kpi:" <> event)}
    end)
  end

  @spec security_kpi_payload(binary(), keyword()) :: map()
  def security_kpi_payload(event, opts \\ []) do
    %{
      kind: "record",
      event_type: event,
      member_ref_hash: member_ref_hash(Keyword.get(opts, :account_id)),
      surface: kpi_surface(Keyword.get(opts, :surface)),
      occurred_at: DateTime.utc_now() |> DateTime.to_iso8601()
    }
  end

  @spec security_kpi_persisted(keyword()) :: {:ok, map()} | {:error, term()}
  def security_kpi_persisted(opts \\ []) do
    if Keyword.get(opts, :enabled, database_configured?()) do
      runner = Keyword.get(opts, :runner, &OperatorCommand.run/3)

      case runner.("security_kpi_event", %{kind: "counts"}, @kpi_record_timeout_ms) do
        {:ok, %{"ok" => true, "counts" => counts}} when is_map(counts) ->
          {:ok,
           Map.new(@kpi_events, fn event ->
             {event, kpi_count(Map.get(counts, event))}
           end)}

        {:ok, result} ->
          {:error, result}

        {:error, reason} ->
          {:error, reason}
      end
    else
      {:error, :database_not_configured}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  @spec security_kpi_report(keyword()) :: %{kpi: map(), source: binary()}
  def security_kpi_report(opts \\ []) do
    memory = security_kpi()

    case security_kpi_persisted(opts) do
      {:ok, persisted} ->
        merged =
          Map.new(@kpi_events, fn event ->
            {event, max(Map.get(persisted, event, 0), Map.get(memory, event, 0))}
          end)

        %{kpi: merged, source: "database"}

      {:error, _reason} ->
        %{kpi: memory, source: "memory"}
    end
  end

  defp grant_ttl(ttl_ms) when is_integer(ttl_ms),
    do: ttl_ms |> max(1) |> min(@member_grant_ttl_ms)

  defp grant_ttl(_ttl_ms), do: @member_grant_ttl_ms

  defp grant_generation_key(identifier),
    do: "ac:grant_generation:" <> subject_hash("account", identifier)

  defp schedule_grant_expiry(identifier, ttl_ms, generation) do
    Task.start(fn ->
      Process.sleep(ttl_ms)

      current = EtsRegistry.count(@registry, grant_generation_key(identifier))

      if current == generation and not member_grant_active?(identifier) do
        record_kpi("grant_expired", account_id: identifier)
      end
    end)

    :ok
  rescue
    _ -> :ok
  end

  defp persist_kpi(event, opts) do
    if Keyword.get(opts, :enabled, database_configured?()) do
      payload = security_kpi_payload(event, opts)
      runner = Keyword.get(opts, :runner, &OperatorCommand.run/3)

      if Keyword.get(opts, :sync, false) do
        run_kpi_record(runner, payload)
      else
        Task.start(fn -> run_kpi_record(runner, payload) end)
      end
    end

    :ok
  rescue
    _ -> :ok
  end

  defp run_kpi_record(runner, payload) do
    case runner.("security_kpi_event", payload, @kpi_record_timeout_ms) do
      {:ok, %{"ok" => true}} ->
        :ok

      _other ->
        Logger.warning("security kpi record failed event=#{payload.event_type}")
        :error
    end
  rescue
    _ ->
      Logger.warning("security kpi record error event=#{payload.event_type}")
      :error
  end

  defp database_configured? do
    System.get_env("DATABASE_DISABLED") != "1" and
      System.get_env("DATABASE_SERVICE") not in [nil, ""]
  end

  defp member_ref_hash(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> subject_hash("account", identifier)
      {:error, _} -> nil
    end
  end

  defp kpi_surface(surface) when is_binary(surface) do
    if Regex.match?(~r/^[a-z0-9_]{1,60}$/, surface), do: surface, else: nil
  end

  defp kpi_surface(_surface), do: nil

  defp kpi_count(value) when is_integer(value) and value > 0, do: value
  defp kpi_count(_value), do: 0

  defp state_present?(kind, account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> entry_present?(kind, identifier)
      {:error, _} -> false
    end
  end

  @spec ip_ref(tuple() | binary()) :: binary()
  def ip_ref(ip) do
    case normalize_ip(ip) do
      {:ok, tuple} -> subject_ref("ip", ip_string(tuple))
      {:error, _} -> "unknown"
    end
  end

  @spec account_ref(term()) :: binary()
  def account_ref(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> subject_ref("account", identifier)
      {:error, _} -> "unknown"
    end
  end

  @spec session_ref(term()) :: binary()
  def session_ref(jti) do
    case normalize_identifier(jti) do
      {:ok, identifier} -> subject_ref("jti", identifier)
      {:error, _} -> "unknown"
    end
  end

  @spec audit_denied(binary(), binary()) :: :ok
  def audit_denied(type, ref) when is_binary(type) and is_binary(ref) do
    case EtsRegistry.mark_seen(@registry, "ac:audit:" <> type <> ":" <> ref, @audit_dedupe_ttl_ms) do
      :new -> audit(type, ref, "denied")
      _ -> :ok
    end
  end

  def audit_denied(_type, _ref), do: :ok

  defp audit(type, ref, result) do
    Alerts.record("access_control", type, ref, result)
    :ok
  end

  defp put_entry(kind, normalized, ttl_ms, audit_type) do
    ttl = clamp_ttl(ttl_ms)
    ref = subject_ref(kind, normalized)

    case EtsRegistry.put(@registry, entry_key(kind, normalized), true, ttl) do
      :ok ->
        audit(audit_type, ref, "ok")
        {:ok, %{subject: ref, ttl_ms: ttl}}

      {:error, reason} ->
        audit(audit_type, ref, "error")
        {:error, reason}
    end
  end

  defp delete_entry(kind, normalized, audit_type) do
    ref = subject_ref(kind, normalized)

    case EtsRegistry.delete(@registry, entry_key(kind, normalized)) do
      :ok ->
        audit(audit_type, ref, "ok")
        {:ok, %{subject: ref}}

      {:error, reason} ->
        audit(audit_type, ref, "error")
        {:error, reason}
    end
  end

  defp entry_present?(kind, normalized) do
    match?({:ok, _}, EtsRegistry.get(@registry, entry_key(kind, normalized)))
  end

  defp entry_key(kind, normalized), do: "ac:" <> kind <> ":" <> subject_hash(kind, normalized)

  defp version_key(identifier),
    do: "ac:version:" <> subject_hash("account", identifier)

  defp subject_ref(kind, normalized),
    do: kind |> subject_hash(normalized) |> binary_part(0, 16)

  defp subject_hash(kind, normalized) do
    :crypto.mac(:hmac, :sha256, pepper(), kind <> ":" <> normalized)
    |> Base.encode16(case: :lower)
  end

  defp pepper do
    configured =
      System.get_env("A_ELITE_ESTRANGEIRA_ACCESS_PEPPER") ||
        System.get_env("SECRET_KEY_BASE") ||
        System.get_env("SESSION_SIGNING_SALT")

    if is_binary(configured) and byte_size(configured) >= 32 do
      configured
    else
      case :persistent_term.get({__MODULE__, :pepper}, nil) do
        nil ->
          generated = :crypto.strong_rand_bytes(32)
          :persistent_term.put({__MODULE__, :pepper}, generated)
          generated

        existing ->
          existing
      end
    end
  end

  defp clamp_ttl(nil), do: @default_ttl_ms
  defp clamp_ttl(ttl_ms) when is_integer(ttl_ms), do: ttl_ms |> max(1) |> min(@max_ttl_ms)
  defp clamp_ttl(_ttl_ms), do: @default_ttl_ms

  defp normalize_ip(tuple) when is_tuple(tuple) do
    case :inet.ntoa(tuple) do
      {:error, _} -> {:error, :invalid_ip}
      _charlist -> {:ok, unmap(tuple)}
    end
  end

  defp normalize_ip(binary) when is_binary(binary) do
    case :inet.parse_address(String.to_charlist(String.trim(binary))) do
      {:ok, tuple} -> {:ok, unmap(tuple)}
      {:error, _} -> {:error, :invalid_ip}
    end
  end

  defp normalize_ip(_other), do: {:error, :invalid_ip}

  defp unmap({0, 0, 0, 0, 0, 0xFFFF, high, low}) do
    {div(high, 256), rem(high, 256), div(low, 256), rem(low, 256)}
  end

  defp unmap(tuple), do: tuple

  defp ip_string(tuple), do: tuple |> :inet.ntoa() |> List.to_string()

  defp reject_unbannable(tuple) do
    if loopback?(tuple) or unspecified?(tuple) do
      {:error, :loopback_not_bannable}
    else
      :ok
    end
  end

  defp loopback?({127, _b, _c, _d}), do: true
  defp loopback?({0, 0, 0, 0, 0, 0, 0, 1}), do: true
  defp loopback?(_tuple), do: false

  defp unspecified?({0, 0, 0, 0}), do: true
  defp unspecified?({0, 0, 0, 0, 0, 0, 0, 0}), do: true
  defp unspecified?(_tuple), do: false

  defp normalize_identifier(identifier) when is_integer(identifier) do
    normalize_identifier(Integer.to_string(identifier))
  end

  defp normalize_identifier(identifier) when is_binary(identifier) do
    trimmed = String.trim(identifier)

    if byte_size(trimmed) in 1..@max_identifier_bytes do
      {:ok, trimmed}
    else
      {:error, :invalid_identifier}
    end
  end

  defp normalize_identifier(_other), do: {:error, :invalid_identifier}
end
