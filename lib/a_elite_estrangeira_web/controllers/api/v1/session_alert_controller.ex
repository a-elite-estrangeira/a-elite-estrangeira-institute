defmodule AEliteEstrangeiraWeb.Api.V1.SessionAlertController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  def create(conn, params) do
    case AEliteEstrangeira.Backpressure.check(:session_alert) do
      :ok -> accept(conn, params)
      {:shed, retry_after_ms} -> shed(conn, retry_after_ms)
    end
  end

  defp shed(conn, retry_after_ms) do
    conn
    |> put_resp_header("retry-after", Integer.to_string(div(retry_after_ms + 999, 1000)))
    |> put_status(:too_many_requests)
    |> json(%{error: "backpressure", retry_after_ms: retry_after_ms})
  end

  defp accept(conn, params) do
    language_code =
      case params["language_code"] do
        code when is_binary(code) ->
          case AEliteEstrangeira.Detection.LanguageCatalog.lookup(code) do
            {:ok, entry} -> entry.code
            {:error, _reason} -> "en"
          end

        _ ->
          "en"
      end

    state =
      AEliteEstrangeira.Detection.DetectionLifecycle.normalize_state(
        params["state"] || params["status"]
      )

    alert = %{
      token_hash: params["token_hash"],
      category: params["category"],
      severity: params["severity"],
      state: state,
      status: AEliteEstrangeira.Detection.DetectionLifecycle.status_for(state),
      language_code: language_code,
      signals: if(is_map(params["signals"]), do: params["signals"], else: %{}),
      detected_at: params["detected_at"]
    }

    collection_complete =
      is_binary(alert.token_hash) and alert.token_hash != "" and
        is_binary(alert.category) and alert.category != ""

    dispatch_alert =
      alert
      |> Map.put(:type, alert.category)
      |> Map.put(:collection_complete, collection_complete)
      |> Map.put(
        :analysis_verified,
        AEliteEstrangeira.Detection.DetectionLifecycle.known_type?(alert.category)
      )

    Task.Supervisor.start_child(AEliteEstrangeira.TaskSupervisor, fn ->
      AEliteEstrangeira.Detection.SiemDispatcher.dispatch(dispatch_alert)
    end)

    conn
    |> put_status(:accepted)
    |> json(%{
      alert: Map.delete(alert, :signals),
      analytics: AEliteEstrangeira.Detection.Analytics.alert_summary(dispatch_alert)
    })
  end
end
