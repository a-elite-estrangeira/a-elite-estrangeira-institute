defmodule AEliteEstrangeiraWeb.IlluminatiWhatsAppLeadsLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  alias AEliteEstrangeira.WhatsApp.Workspace

  embed_templates("*.html")

  @impl true
  def render(assigns), do: illuminati_whatsapp_leads_live(assigns)

  @impl true
  def mount(_params, _session, socket) do
    overview = Workspace.overview()

    {:ok,
     assign(socket,
       users: overview.users,
       channels: overview.channels,
       communities: overview.communities,
       groups: overview.groups,
       storage: overview.storage,
       preview: Workspace.preview(Workspace.sample_detection(), overview.users),
       error: nil
     )}
  end

  @impl true
  def handle_event("toggle_automation", %{"kind" => kind, "id" => id}, socket) do
    key =
      case kind do
        "channels" -> :channels
        "communities" -> :communities
        "groups" -> :groups
        _ -> nil
      end

    if key do
      items = Workspace.toggle_automation(Map.fetch!(socket.assigns, key), id)
      socket = assign(socket, key, items)
      {:noreply, persist(socket)}
    else
      {:noreply, socket}
    end
  end

  def handle_event("add_user", %{"name" => name}, socket) do
    case Workspace.add_user(socket.assigns.users, name) do
      {:ok, users} ->
        socket =
          assign(socket,
            users: users,
            preview: Workspace.preview(Workspace.sample_detection(), users),
            error: nil
          )

        {:noreply, persist(socket)}

      {:error, :too_many_users} ->
        {:noreply, assign(socket, error: "Simulated user limit reached")}

      {:error, _} ->
        {:noreply, assign(socket, error: "Name is required")}
    end
  end

  def handle_event("simulate", _params, socket) do
    {:noreply,
     assign(socket,
       preview: Workspace.preview(Workspace.sample_detection(), socket.assigns.users)
     )}
  end

  defp persist(socket) do
    state = %{
      users: socket.assigns.users,
      channels: socket.assigns.channels,
      communities: socket.assigns.communities,
      groups: socket.assigns.groups
    }

    case Workspace.save_state(state) do
      :ok ->
        assign(socket, error: nil)

      {:error, _reason} ->
        assign(socket, error: "Change kept for this session only: local state could not be saved")
    end
  end
end
