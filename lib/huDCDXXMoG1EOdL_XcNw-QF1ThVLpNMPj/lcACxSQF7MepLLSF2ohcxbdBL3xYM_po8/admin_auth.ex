defmodule AEliteEstrangeiraWeb.Plugs.AdminAuth do
  @moduledoc """
  Server-side admin authentication for the access-control routes.

  The credential is read from the `A_ELITE_ESTRANGEIRA_ADMIN_TOKEN`
  environment variable on every request and compared in constant
  time: both sides are SHA-256 hashed first, so
  `Plug.Crypto.secure_compare/2` always compares equal-length
  binaries and leaks neither content nor length. No account or
  password is invented: when the variable is unset or shorter than
  32 bytes the pipeline fails closed with `503 admin_disabled`.

  Denied attempts are audited through `Alerts` with a hashed
  reference of the real `conn.remote_ip` only; forwarded headers
  are never trusted and the presented token is never logged.
  """

  @behaviour Plug

  import Plug.Conn

  alias AEliteEstrangeira.AccessControl

  @env_var "A_ELITE_ESTRANGEIRA_ADMIN_TOKEN"
  @min_token_bytes 32

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    expected = System.get_env(@env_var)

    cond do
      not (is_binary(expected) and byte_size(expected) >= @min_token_bytes) ->
        AccessControl.audit_denied("admin_disabled", AccessControl.ip_ref(conn.remote_ip))
        deny(conn, 503, "admin_disabled")

      authorized?(conn, expected) ->
        assign(conn, :admin_authenticated, true)

      true ->
        AccessControl.audit_denied("admin_auth_denied", AccessControl.ip_ref(conn.remote_ip))

        conn
        |> put_resp_header("www-authenticate", "Bearer")
        |> deny(401, "unauthorized")
    end
  end

  defp authorized?(conn, expected) do
    with [header] <- get_req_header(conn, "authorization"),
         [scheme, token] <- String.split(header, " ", parts: 2),
         true <- String.downcase(scheme) == "bearer",
         true <- token != "" and token == String.trim(token),
         false <- String.contains?(token, " ") do
      Plug.Crypto.secure_compare(
        :crypto.hash(:sha256, token),
        :crypto.hash(:sha256, expected)
      )
    else
      _ -> false
    end
  end

  defp deny(conn, status, error) do
    conn
    |> put_resp_header("cache-control", "no-store")
    |> put_resp_content_type("application/json")
    |> send_resp(status, Jason.encode!(%{error: error}))
    |> halt()
  end
end
