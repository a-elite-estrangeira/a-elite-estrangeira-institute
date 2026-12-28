defmodule AEliteEstrangeiraWeb.Plugs.AccessGuard do
  @moduledoc false

  @behaviour Plug

  import Plug.Conn

  alias AEliteEstrangeira.AccessControl

  @impl true
  def init(opts), do: Keyword.get(opts, :format, :json)

  @impl true
  def call(conn, format) do
    cond do
      AccessControl.ip_banned?(conn.remote_ip) ->
        AccessControl.audit_denied("ip_ban_enforced", AccessControl.ip_ref(conn.remote_ip))
        deny(conn, format)

      true ->
        check_session(conn, format)
    end
  end

  defp check_session(conn, format) do
    conn = maybe_fetch_session(conn)
    account_id = session_value(conn, ["account_id", :account_id])
    jti = session_value(conn, ["session_jti", "jti", :session_jti, :jti])
    version = session_version(session_value(conn, ["session_version", :session_version]))

    cond do
      present?(account_id) and AccessControl.account_banned?(account_id) ->
        AccessControl.audit_denied("account_ban_enforced", AccessControl.account_ref(account_id))
        conn |> drop_session() |> deny(format)

      present?(jti) and AccessControl.session_revoked?(jti) ->
        AccessControl.audit_denied("session_revoke_enforced", AccessControl.session_ref(jti))
        conn |> drop_session() |> deny(format)

      present?(account_id) and AccessControl.screen_locked?(account_id) ->
        AccessControl.audit_denied(
          "screen_lock_enforced",
          AccessControl.account_ref(account_id)
        )

        deny_state(conn, format, "screen_locked")

      present?(account_id) and AccessControl.account_paused?(account_id) ->
        AccessControl.audit_denied(
          "session_pause_enforced",
          AccessControl.account_ref(account_id)
        )

        deny_state(conn, format, "session_paused")

      present?(account_id) and AccessControl.session_version_revoked?(account_id, version) ->
        AccessControl.audit_denied(
          "session_version_enforced",
          AccessControl.account_ref(account_id)
        )

        conn |> drop_session() |> deny(format)

      true ->
        conn
    end
  end

  defp present?(value), do: is_binary(value) or is_integer(value)

  defp session_version(version) when is_integer(version), do: version

  defp session_version(version) when is_binary(version) do
    case Integer.parse(version) do
      {parsed, ""} -> parsed
      _ -> nil
    end
  end

  defp session_version(_version), do: nil

  defp maybe_fetch_session(conn) do
    if Map.has_key?(conn.private, :plug_session_fetch) do
      fetch_session(conn)
    else
      conn
    end
  end

  defp session_value(conn, keys) do
    Enum.find_value(keys, fn key ->
      try do
        get_session(conn, key)
      rescue
        ArgumentError -> nil
      end
    end)
  end

  defp drop_session(conn) do
    if Map.has_key?(conn.private, :plug_session_fetch) do
      configure_session(conn, drop: true)
    else
      conn
    end
  end

  defp deny_state(conn, :html, state) do
    label = if state == "screen_locked", do: "Screen locked", else: "Session paused"

    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("text/plain")
    |> send_resp(423, label)
    |> halt()
  end

  defp deny_state(conn, _format, state) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/json")
    |> send_resp(423, Jason.encode!(%{error: state}))
    |> halt()
  end

  defp deny(conn, :html) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("text/plain")
    |> send_resp(403, "Forbidden")
    |> halt()
  end

  defp deny(conn, _format) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/json")
    |> send_resp(403, Jason.encode!(%{error: "forbidden"}))
    |> halt()
  end
end
