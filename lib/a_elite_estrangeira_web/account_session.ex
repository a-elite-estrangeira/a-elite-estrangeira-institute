defmodule AEliteEstrangeiraWeb.AccountSession do
  @moduledoc false

  import Plug.Conn

  alias AEliteEstrangeira.{AccessControl, Accounts}

  def current_account(conn) do
    account_id = get_session(conn, "account_id")
    version = get_session(conn, "session_version")
    account = Accounts.get_public(account_id)

    cond do
      is_nil(account) ->
        nil

      not is_integer(version) ->
        nil

      version != current_version(account.id) ->
        nil

      AccessControl.account_banned?(account.id) ->
        nil

      true ->
        account
    end
  end

  def put_account(conn, account, account_version) do
    version = max(account_version || 0, AccessControl.account_session_version(account.id))

    conn
    |> configure_session(renew: true)
    |> put_session("account_id", account.id)
    |> put_session("session_version", version)
    |> put_session("session_jti", random_id())
  end

  def drop(conn), do: configure_session(conn, drop: true)

  defp current_version(account_id) do
    max(
      Accounts.session_version(account_id) || 0,
      AccessControl.account_session_version(account_id)
    )
  end

  defp random_id do
    24 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
  end
end
