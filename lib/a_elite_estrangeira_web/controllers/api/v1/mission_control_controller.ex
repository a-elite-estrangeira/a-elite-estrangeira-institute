defmodule AEliteEstrangeiraWeb.Api.V1.MissionControlController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.SurfaceBackend

  @actions ["configure", "arm", "stop", "next_question"]

  def index(conn, _params) do
    json(conn, overview())
  end

  def run_action(conn, %{"action" => action} = params) when action in @actions do
    if SurfaceBackend.surface_open?(:mission_control) do
      Phoenix.PubSub.broadcast(
        AEliteEstrangeira.PubSub,
        "mission-control-backend",
        {:mission_backend_action, action, params}
      )

      conn
      |> put_status(202)
      |> json(%{action: action, state: "accepted", overview: overview()})
    else
      conn
      |> put_status(409)
      |> json(%{action: action, state: "surface_not_open", overview: overview()})
    end
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: @actions})
  end

  defp overview do
    %{
      surface_open: SurfaceBackend.surface_open?(:mission_control),
      monitor: SurfaceBackend.snapshot(:mission_control),
      actions: @actions
    }
  end
end
