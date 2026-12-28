defmodule AEliteEstrangeira.Detection.IocStore do
  @moduledoc false

  def active?(ioc, now), do: ioc.expires_at > now

  def match(iocs, value_hash, now) do
    Enum.any?(iocs, &(&1.value_hash == value_hash and active?(&1, now)))
  end
end
