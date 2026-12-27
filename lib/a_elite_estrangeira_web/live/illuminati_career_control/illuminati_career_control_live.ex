defmodule AEliteEstrangeiraWeb.IlluminatiCareerControlLive do

  use AEliteEstrangeiraWeb, :live_view

  @known "Career surface opens inside Career Control"
  @default_to_discover "Which roles, people or signals need action today?"

  def mount(params, _session, socket) do
    {to_discover, check} = direction(params["objective"])

    socket =
      assign(socket,
        direction_known: @known,
        direction_to_discover: to_discover,
        direction_check: check
      )

    {:ok, socket}
  end

  defp direction(objective) do
    objective
    |> to_string()
    |> String.split()
    |> Enum.join(" ")
    |> String.slice(0, 160)
    |> case do
      "" -> {@default_to_discover, "ready to collect, default direction"}
      value -> {value, "ready to collect"}
    end
  end
end
