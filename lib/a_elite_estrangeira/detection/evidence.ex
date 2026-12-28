defmodule AEliteEstrangeira.Detection.Evidence do
  @moduledoc false

  def seal(payload) do
    %{
      sha256: :crypto.hash(:sha256, payload) |> Base.encode16(case: :lower),
      sealed_at: DateTime.utc_now() |> DateTime.to_iso8601()
    }
  end

  def verify(payload, %{sha256: sha}), do: seal(payload).sha256 == sha
end
