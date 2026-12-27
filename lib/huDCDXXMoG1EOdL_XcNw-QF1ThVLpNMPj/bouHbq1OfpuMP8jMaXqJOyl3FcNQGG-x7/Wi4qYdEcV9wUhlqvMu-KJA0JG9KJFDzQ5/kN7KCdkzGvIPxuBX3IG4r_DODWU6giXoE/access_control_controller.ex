defmodule AEliteEstrangeiraWeb.Api.V1.AccessControlController do
  @moduledoc """
  Admin-only temporary access control: IP bans, account bans and
  session revocations, all volatile ETS entries with a TTL of at
  most 24 hours (see `AEliteEstrangeira.AccessControl`).

  Every route sits behind the `:admin_api` pipeline (Bearer token
  from the server environment). Responses carry only a truncated
  hashed subject reference, never the raw address or identifier,
  and every action is audited through `Alerts`.
  """

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.AccessControl

  @max_ttl_seconds 86_400

  def ban_ip(conn, params) do
    with {:ok, ttl_ms} <- ttl_ms(params) do
      respond(conn, AccessControl.ban_ip(params["ip"], ttl_ms), 201, "ip_banned")
    else
      :error -> invalid(conn, "invalid_ttl_seconds")
    end
  end

  def unban_ip(conn, params) do
    respond(conn, AccessControl.unban_ip(params["ip"]), 200, "ip_unbanned")
  end

  def ban_account(conn, params) do
    with {:ok, ttl_ms} <- ttl_ms(params) do
      respond(
        conn,
        AccessControl.ban_account(params["account_id"], ttl_ms),
        201,
        "account_banned"
      )
    else
      :error -> invalid(conn, "invalid_ttl_seconds")
    end
  end

  def unban_account(conn, params) do
    respond(conn, AccessControl.unban_account(params["account_id"]), 200, "account_unbanned")
  end

  def revoke_session(conn, params) do
    with {:ok, ttl_ms} <- ttl_ms(params) do
      respond(conn, AccessControl.revoke_session(params["jti"], ttl_ms), 201, "session_revoked")
    else
      :error -> invalid(conn, "invalid_ttl_seconds")
    end
  end

  def revoke_account_sessions(conn, params) do
    case AccessControl.revoke_account_sessions(params["account_id"]) do
      {:ok, %{subject: subject, session_version: version}} ->
        json(conn, %{
          status: "account_sessions_revoked",
          subject: subject,
          session_version: version
        })

      {:error, reason} ->
        error_response(conn, reason)
    end
  end

  defp respond(conn, {:ok, result}, status, label) do
    body =
      case result do
        %{subject: subject, ttl_ms: ttl_ms} ->
          %{status: label, subject: subject, ttl_seconds: div(ttl_ms, 1_000)}

        %{subject: subject} ->
          %{status: label, subject: subject}
      end

    conn |> put_status(status) |> json(body)
  end

  defp respond(conn, {:error, reason}, _status, _label), do: error_response(conn, reason)

  defp error_response(conn, reason)
       when reason in [:invalid_ip, :invalid_identifier, :loopback_not_bannable] do
    invalid(conn, Atom.to_string(reason))
  end

  defp error_response(conn, _reason) do
    conn
    |> put_status(:service_unavailable)
    |> json(%{error: "access_control_unavailable"})
  end

  defp invalid(conn, error) do
    conn |> put_status(:unprocessable_entity) |> json(%{error: error})
  end

  # `ttl_seconds` is optional; when present it must be an integer in
  # 1..86400. `nil` lets AccessControl apply its own default.
  defp ttl_ms(params) do
    case params["ttl_seconds"] do
      nil ->
        {:ok, nil}

      seconds when is_integer(seconds) and seconds in 1..@max_ttl_seconds ->
        {:ok, seconds * 1_000}

      seconds when is_binary(seconds) ->
        case Integer.parse(seconds) do
          {parsed, ""} when parsed in 1..@max_ttl_seconds -> {:ok, parsed * 1_000}
          _ -> :error
        end

      _other ->
        :error
    end
  end
end
