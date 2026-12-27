defmodule AEliteEstrangeiraWeb.IlluminatiWhatsappLeadsLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  alias AEliteEstrangeira.Whatsapp.Workspace

  def mount(_params, _session, socket) do
    overview = Workspace.overview()

    {:ok,
     assign(socket,
       users: overview.users,
       channels: overview.channels,
       communities: overview.communities,
       groups: overview.groups,
       preview: Workspace.preview(),
       error: nil
     )}
  end

  def handle_event("toggle_automation", %{"kind" => kind, "id" => id}, socket) do
    key =
      case kind do
        "channels" -> :channels
        "communities" -> :communities
        "groups" -> :groups
        _ -> nil
      end

    if key do
      {:noreply,
       assign(socket, key, Workspace.toggle_automation(Map.fetch!(socket.assigns, key), id))}
    else
      {:noreply, socket}
    end
  end

  def handle_event("add_user", %{"name" => name}, socket) do
    case Workspace.add_user(socket.assigns.users, name) do
      {:ok, users} ->
        {:noreply, assign(socket, users: users, preview: Workspace.preview(Workspace.sample_detection(), users), error: nil)}

      {:error, _} ->
        {:noreply, assign(socket, error: "Name is required")}
    end
  end

  def handle_event("simulate", _params, socket) do
    {:noreply,
     assign(socket, preview: Workspace.preview(Workspace.sample_detection(), socket.assigns.users))}
  end
end
