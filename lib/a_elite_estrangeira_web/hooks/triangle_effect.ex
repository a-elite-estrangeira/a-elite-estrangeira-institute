defmodule AEliteEstrangeiraWeb.TriangleEffect do

  def enabled?, do: true

  def attribute_value, do: if(enabled?(), do: "on", else: "off")
end
