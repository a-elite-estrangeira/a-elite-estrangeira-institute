defmodule AEliteEstrangeiraWeb.Api.V1.DwbMonitoringController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.Detection.Phases
  alias AEliteEstrangeira.Detection.SiemDispatcher
  alias AEliteEstrangeira.SurfaceBackend
  alias AEliteEstrangeira.WhatsApp.Workspace

  def index(conn, _params) do
    json(conn, overview())
  end

  def run_action(conn, %{"action" => "simulate_dispatch"}) do
    case SurfaceBackend.snapshot(:dwb_monitoring) do
      %{detection: detection} = snapshot when is_list(detection) and detection != [] ->
        dispatch =
          SiemDispatcher.simulate(
            detection,
            Workspace.users(),
            min_severity: "medium",
            gate: true,
            integrity: snapshot[:integrity],
            verification: snapshot[:verification],
            basis: :scan
          )

        json(conn, %{action: "simulate_dispatch", dispatch: dispatch, overview: overview()})

      _ ->
        conn
        |> put_status(409)
        |> json(%{action: "simulate_dispatch", state: "no_scan", overview: overview()})
    end
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: ["simulate_dispatch"]})
  end

  defp overview do
    %{
      planning: Phases.planning_lines(),
      surface_open: SurfaceBackend.surface_open?(:dwb_monitoring),
      scan: SurfaceBackend.snapshot(:dwb_monitoring),
      actions: ["simulate_dispatch"]
    }
  end
end
