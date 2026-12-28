defmodule AEliteEstrangeiraWeb.IlluminatiBhvTelegramLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  alias AEliteEstrangeira.BhvDirection

  @impl true
  def mount(params, _session, socket) do
    direction = BhvDirection.direction(params["objective"])

    socket =
      assign(socket,
        direction_known: direction.known,
        direction_to_discover: direction.to_discover,
        direction_check: direction.check
      )

    {:ok, socket}
  end
end
