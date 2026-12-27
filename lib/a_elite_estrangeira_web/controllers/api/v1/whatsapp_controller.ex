defmodule AEliteEstrangeiraWeb.Api.V1.WhatsappController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.Whatsapp.Workspace

  def index(conn, _params) do
    json(conn, Workspace.overview())
  end

  def run_action(conn, %{"action" => "add_user", "name" => name}) do
    state = Workspace.state()

    case Workspace.add_user(state.users, name) do
      {:ok, users} ->
        :ok = Workspace.save_state(%{state | users: users})
        json(conn, %{action: "add_user", state: "added", overview: Workspace.overview()})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{action: "add_user", state: "error", error: to_string(reason)})
    end
  end

  def run_action(conn, %{"action" => "toggle_automation", "kind" => kind, "id" => id})
      when kind in ["channels", "communities", "groups"] do
    state = Workspace.state()
    key = String.to_existing_atom(kind)
    items = Workspace.toggle_automation(Map.fetch!(state, key), id)
    :ok = Workspace.save_state(Map.put(state, key, items))
    json(conn, %{action: "toggle_automation", state: "toggled", overview: Workspace.overview()})
  end

  def run_action(conn, %{"action" => "simulate"}) do
    preview = Workspace.preview(Workspace.sample_detection(), Workspace.users())
    json(conn, %{action: "simulate", preview: preview, overview: Workspace.overview()})
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: ["add_user", "toggle_automation", "simulate"]})
  end

  def preview(conn, params) do
    {detection, basis} =
      case Map.get(params, "detection") do
        rows when is_list(rows) -> {Enum.map(rows, &atomize_row/1), :input}
        _ -> {Workspace.sample_detection(), :sample}
      end

    json(conn, Workspace.preview(detection, Workspace.users(), basis))
  end

  defp atomize_row(row) when is_map(row) do
    %{
      type: Map.get(row, "type", "Other log"),
      severity: Map.get(row, "severity"),
      files: Map.get(row, "files", 0),
      lines: Map.get(row, "lines", 0),
      sla: Map.get(row, "sla"),
      action: Map.get(row, "action"),
      state: Map.get(row, "state", "observed"),
      acknowledged_at: Map.get(row, "acknowledged_at")
    }
  end

  defp atomize_row(_row), do: %{type: "Other log", files: 0, lines: 0, state: "observed"}
end
