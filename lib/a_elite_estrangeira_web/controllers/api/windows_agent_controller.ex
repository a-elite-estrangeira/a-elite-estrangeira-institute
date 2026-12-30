defmodule AEliteEstrangeiraWeb.Api.WindowsAgentController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.WindowsAgent

  def show(conn, _params), do: json(conn, WindowsAgent.status())

  def prepare(conn, _params), do: json(conn, WindowsAgent.prepare())
end
