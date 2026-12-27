defmodule AEliteEstrangeiraWeb.Api.V1.SessionStateController do
  use AEliteEstrangeiraWeb, :controller

  def show(conn, _params) do
    json(conn, %{state: AEliteEstrangeira.SessionState.get()})
  end
end
