defmodule AEliteEstrangeiraWeb.HomeLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  @impl true
  def mount(_params, _session, socket) do
    {:ok, assign(socket, account_menu_open: false)}
  end

  @impl true
  def handle_event("toggle_account_menu", _params, socket) do
    {:noreply, assign(socket, account_menu_open: not socket.assigns.account_menu_open)}
  end
end
