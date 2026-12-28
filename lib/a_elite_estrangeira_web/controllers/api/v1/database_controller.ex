defmodule AEliteEstrangeiraWeb.Api.V1.DatabaseController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.DatabaseBoot

  def index(conn, _params) do
    json(conn, DatabaseBoot.status())
  end

  def run_action(conn, %{"action" => "start"}) do
    DatabaseBoot.ensure_started()
    json(conn, %{action: "start", database: DatabaseBoot.status()})
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: ["start"]})
  end
end
