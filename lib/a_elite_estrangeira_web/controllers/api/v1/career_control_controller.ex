defmodule AEliteEstrangeiraWeb.Api.V1.CareerControlController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.BrowserProfileImport
  alias AEliteEstrangeira.CareerSession

  def index(conn, params) do
    json(conn, overview(params["objective"]))
  end

  def run_action(conn, %{"action" => "import"}) do
    Task.Supervisor.start_child(AEliteEstrangeira.TaskSupervisor, fn -> BrowserProfileImport.import_personal() end)

    conn
    |> put_status(202)
    |> json(%{action: "import", state: "importing", overview: overview(nil)})
  end

  def run_action(conn, %{"action" => "check_session"}) do
    json(conn, %{action: "check_session", overview: overview(nil)})
  end

  def run_action(conn, %{"action" => "remove_import", "confirm" => true}) do
    case BrowserProfileImport.remove_import([], true) do
      :ok -> json(conn, %{action: "remove_import", state: "removed", overview: overview(nil)})
      {:error, reason} -> json(conn, %{action: "remove_import", state: "error", error: inspect(reason)})
    end
  end

  def run_action(conn, %{"action" => "remove_import"}) do
    conn
    |> put_status(422)
    |> json(%{action: "remove_import", state: "confirmation_required"})
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: ["import", "check_session", "remove_import"]})
  end

  defp overview(objective) do
    profiles = BrowserProfileImport.detect()
    personal = Enum.find(profiles, &(&1.name == BrowserProfileImport.profile_name()))
    check = BrowserProfileImport.check_session()

    %{
      direction: CareerSession.direction(objective),
      session: %{
        state: check.state,
        label: CareerSession.label(check.state),
        action: CareerSession.action(check.state),
        checked_at: check.checked_at,
        profile: CareerSession.profile_name(),
        locale: CareerSession.locale()
      },
      profiles: Enum.map(profiles, &Map.delete(&1, :path)),
      personal_detected: personal != nil,
      import_status: BrowserProfileImport.import_status(),
      actions: ["import", "check_session", "remove_import"]
    }
  end
end
