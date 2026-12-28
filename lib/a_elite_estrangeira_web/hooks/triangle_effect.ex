defmodule AEliteEstrangeiraWeb.TriangleEffect do
  @moduledoc false

  def enabled?, do: true

  def attribute_value, do: if(enabled?(), do: "on", else: "off")
end
