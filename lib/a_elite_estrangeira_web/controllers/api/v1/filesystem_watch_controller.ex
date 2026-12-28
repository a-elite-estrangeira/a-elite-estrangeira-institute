defmodule AEliteEstrangeiraWeb.Api.V1.FilesystemWatchController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.FilesystemWatch

  def index(conn, _params) do
    json(conn, FilesystemWatch.status())
  end

  def run_action(conn, %{"action" => "scan"}) do
    json(conn, %{action: "scan", filesystem_watch: FilesystemWatch.scan()})
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: ["scan"]})
  end
end
