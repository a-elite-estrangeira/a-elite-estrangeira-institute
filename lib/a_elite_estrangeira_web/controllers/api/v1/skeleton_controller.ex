defmodule AEliteEstrangeiraWeb.Api.V1.SkeletonController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.SkeletonStore

  def index(conn, _params) do
    root = SkeletonStore.root()

    json(conn, %{
      skeleton: SkeletonStore.status(),
      hooks: if(root, do: SkeletonStore.list_hooks(root), else: []),
      hook_state: if(root, do: SkeletonStore.read_hook_state(root)),
      goals: if(root, do: SkeletonStore.list_goals(root), else: [])
    })
  end

  def run_action(conn, %{"action" => "append_memory"} = params) do
    respond(conn, SkeletonStore.append_memory(params["section"], params["text"] || ""))
  end

  def run_action(conn, %{"action" => "save_hook", "event" => event}) do
    respond(conn, SkeletonStore.save_hook(event))
  end

  def run_action(conn, %{"action" => "delete_hook", "objective" => objective}) do
    respond(conn, SkeletonStore.delete_hook(objective))
  end

  def run_action(conn, %{"action" => "save_hook_state"} = params) do
    respond(conn, SkeletonStore.save_hook_state(params["state"]))
  end

  def run_action(conn, %{"action" => "create_goal"} = params) do
    respond(conn, SkeletonStore.create_goal(params["title"] || "", params["description"] || ""))
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{
      error: "unknown action",
      actions: ~w(append_memory save_hook delete_hook save_hook_state create_goal)
    })
  end

  defp respond(conn, {:ok, result}), do: json(conn, %{ok: true, result: result})

  defp respond(conn, {:error, error}) do
    conn |> put_status(422) |> json(%{ok: false, error: error})
  end
end
