defmodule AEliteEstrangeiraWeb.Api.AskAiController do
  use AEliteEstrangeiraWeb, :controller
  def create(conn, _params), do: json(conn, %{content: "Ask AI is ready."})
end
