defmodule AEliteEstrangeiraWeb.Api.V1.BhvTelegramController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.BhvDirection

  def index(conn, params) do
    json(conn, overview(params["objective"]))
  end

  def run_action(conn, %{"action" => "set_direction"} = params) do
    json(conn, %{action: "set_direction", overview: overview(params["objective"])})
  end

  def run_action(conn, %{"action" => "check_session"}) do
    json(conn, %{action: "check_session", overview: overview(nil)})
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: ["set_direction", "check_session"]})
  end

  defp overview(objective) do
    %{
      direction: BhvDirection.direction(objective),
      surface: "embedded",
      session: %{state: "unknown", label: "Session is checked from visible markers only"},
      actions: ["set_direction", "check_session"]
    }
  end
end
