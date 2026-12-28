defmodule AEliteEstrangeira.Detection.PhaseScore do
  @moduledoc false

  @weights %{recon: 1, exec: 3, persistence: 4, lateral: 5, exfiltration: 5}
  def score(phase, rare?), do: Map.get(@weights, phase, 0) * if(rare?, do: 2, else: 1)
end
