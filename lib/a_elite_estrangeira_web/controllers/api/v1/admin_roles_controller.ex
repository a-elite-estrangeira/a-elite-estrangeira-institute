defmodule AEliteEstrangeiraWeb.Api.V1.AdminRolesController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.AdminRoles
  alias AEliteEstrangeiraWeb.AccountSession

  def index(conn, _params) do
    account = AccountSession.current_account(conn)

    conn
    |> put_resp_header("cache-control", "no-store")
    |> json(AdminRoles.payload(conn.remote_ip, account: account))
  end
end
