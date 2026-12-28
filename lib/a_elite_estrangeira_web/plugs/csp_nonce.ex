defmodule AEliteEstrangeiraWeb.Plugs.CspNonce do
  @moduledoc false

  @behaviour Plug

  import Plug.Conn

  @impl true
  def init(opts), do: opts

  @impl true
  def call(conn, _opts) do
    nonce = 18 |> :crypto.strong_rand_bytes() |> Base.encode64()

    conn
    |> put_private(:csp_nonce, nonce)
    |> assign(:csp_nonce, nonce)
  end
end
