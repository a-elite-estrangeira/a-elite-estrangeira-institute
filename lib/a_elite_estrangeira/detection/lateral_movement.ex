defmodule AEliteEstrangeira.Detection.LateralMovement do
  @moduledoc false

  @stages [:logon_type3, :special_logon, :binary_copied, :executed, :persistence]
  def stages(events) do
    present = Enum.filter(@stages, &(&1 in Enum.map(events, fn e -> e.kind end)))
    %{matched: length(present), suspect: length(present) >= 3}
  end

  def fan_out?(destinations), do: length(Enum.uniq(destinations)) >= 5
end
