defmodule AEliteEstrangeira.AccessControl do
  @moduledoc """
  Temporary, volatile access control built on the supervised
  `AEliteEstrangeira.EtsRegistry`. No new ETS table and no database
  table: bans and session revocations live in the registry cache
  (TTL clamped to at most 24 hours) and per-account session versions
  live in the registry counters.

  Limits, by design:

    * volatile: a restart (or a registry restart) clears every ban,
      revocation and version counter;
    * single node: other nodes do not see these entries;
    * identifiers are never stored raw. IP addresses, account
      identifiers and session ids are HMAC-SHA256 hashed with a
      server pepper before they become ETS keys, audit event ids or
      API responses, so an ETS dump or a log line carries no raw
      address or account id;
    * loopback is never bannable and never enforced, so the local
      machine cannot lock itself out. Callers must pass the real
      `conn.remote_ip`; forwarded headers are never consulted here.

  The pepper comes from `A_ELITE_ESTRANGEIRA_ACCESS_PEPPER`,
  `SECRET_KEY_BASE` or `SESSION_SIGNING_SALT` (at least 32 bytes,
  set before boot), falling back to an ephemeral per-boot secret,
  which is safe because the entries themselves are volatile.
  """

  alias AEliteEstrangeira.{Alerts, EtsRegistry}

  @registry EtsRegistry
  @default_ttl_ms 3_600_000
  @revoke_ttl_ms 86_400_000
  @max_ttl_ms 86_400_000
  @audit_dedupe_ttl_ms 60_000
  @max_identifier_bytes 256

  @type result :: {:ok, map()} | {:error, atom()}

  ## IP bans

  @doc """
  Bans `ip` (tuple or string) for `ttl_ms` (default 1 hour, clamped
  to at most 24 hours). Loopback and unspecified addresses are
  refused with `{:error, :loopback_not_bannable}`.
  """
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

  @doc "Lifts an IP ban. Idempotent: unbanning an absent IP is `:ok`."
  @spec unban_ip(tuple() | binary()) :: result()
  def unban_ip(ip) do
    with {:ok, tuple} <- normalize_ip(ip) do
      delete_entry("ip", ip_string(tuple), "ip_unban")
    end
  end

  ## Account bans

  @doc """
  Bans an account identifier (binary or integer) for `ttl_ms`
  (default 1 hour, clamped to at most 24 hours). Enforcement only
  applies when a session actually carries an `account_id`; no
  account system is invented here.
  """
  @spec ban_account(binary() | integer(), integer() | nil) :: result()
  def ban_account(account_id, ttl_ms \\ nil) do
    with {:ok, identifier} <- normalize_identifier(account_id) do
      put_entry("account", identifier, ttl_ms, "account_ban")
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

  ## Session revocation

  @doc """
  Revokes one session id (`jti`) for `ttl_ms` (default 24 hours,
  the registry ceiling). A session carrying that `jti` is refused
  by the guard plug until the entry expires.
  """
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

  @doc """
  Revokes every existing session of an account by bumping its
  session version. Sessions stamped with an older `session_version`
  (or with none) are refused; a fresh sign-in must stamp the
  returned version. The counter lives for the life of the process
  and is cleared by a restart, like every entry here.
  """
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

  @doc "Current session version for an account (`0` when never revoked)."
  @spec account_session_version(term()) :: non_neg_integer()
  def account_session_version(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> EtsRegistry.count(@registry, version_key(identifier))
      {:error, _} -> 0
    end
  end

  @doc """
  Whether a session stamped with `version` predates the account's
  last revocation. No revocation yet means nothing is revoked.
  """
  @spec session_version_revoked?(term(), term()) :: boolean()
  def session_version_revoked?(account_id, version) do
    current = account_session_version(account_id)

    cond do
      current == 0 -> false
      is_integer(version) and version >= current -> false
      true -> true
    end
  end

  ## Subject references and audit

  @doc "Truncated hashed reference for an IP, safe for logs and replies."
  @spec ip_ref(tuple() | binary()) :: binary()
  def ip_ref(ip) do
    case normalize_ip(ip) do
      {:ok, tuple} -> subject_ref("ip", ip_string(tuple))
      {:error, _} -> "unknown"
    end
  end

  @doc "Truncated hashed reference for an account identifier."
  @spec account_ref(term()) :: binary()
  def account_ref(account_id) do
    case normalize_identifier(account_id) do
      {:ok, identifier} -> subject_ref("account", identifier)
      {:error, _} -> "unknown"
    end
  end

  @doc "Truncated hashed reference for a session id."
  @spec session_ref(term()) :: binary()
  def session_ref(jti) do
    case normalize_identifier(jti) do
      {:ok, identifier} -> subject_ref("jti", identifier)
      {:error, _} -> "unknown"
    end
  end

  @doc """
  Audits a denied request through `Alerts`, deduplicated per
  subject and type for one minute so a flood cannot flood the log.
  Only the hashed reference is recorded, never a raw identifier.
  """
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

  ## Entries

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

  # A missing registry (mid-restart) reads as "no entry": bans are
  # volatile and the registry is supervised, so enforcement fails
  # open for the restart window instead of taking the site down.
  # Admin authentication does not depend on the registry.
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

  ## Normalization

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

  # IPv4-mapped IPv6 collapses to the IPv4 tuple so one address
  # cannot hold two identities (and mapped loopback stays loopback).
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
