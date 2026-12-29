defmodule AEliteEstrangeiraWeb.Api.V1.AccessControlController do
  @moduledoc false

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

  def issue_member_grant(conn, params) do
    respond(
      conn,
      AccessControl.issue_member_grant(params["account_id"]),
      201,
      "member_grant_issued"
    )
  end

  def lock_screen(conn, params) do
    with {:ok, ttl_ms} <- ttl_ms(params) do
      respond(conn, AccessControl.lock_screen(params["account_id"], ttl_ms), 201, "screen_locked")
    else
      :error -> invalid(conn, "invalid_ttl_seconds")
    end
  end

  def unlock_screen(conn, params) do
    respond(conn, AccessControl.unlock_screen(params["account_id"]), 200, "screen_unlocked")
  end

  def pause_account(conn, params) do
    with {:ok, ttl_ms} <- ttl_ms(params) do
      respond(
        conn,
        AccessControl.pause_account(params["account_id"], ttl_ms),
        201,
        "session_paused"
      )
    else
      :error -> invalid(conn, "invalid_ttl_seconds")
    end
  end

  def resume_account(conn, params) do
    respond(conn, AccessControl.resume_account(params["account_id"]), 200, "session_resumed")
  end

  def security_kpi(conn, _params) do
    report = AccessControl.security_kpi_report()

    json(conn, %{
      kpi: report.kpi,
      kpi_source: report.source,
      member_grant_ttl_seconds: div(AccessControl.member_grant_ttl_ms(), 1_000)
    })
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
