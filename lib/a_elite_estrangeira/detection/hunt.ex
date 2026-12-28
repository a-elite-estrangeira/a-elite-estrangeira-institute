defmodule AEliteEstrangeira.Detection.Hunt do
  @moduledoc false

  def evaluate(hypothesis, evidence_count) do
    cond do
      evidence_count >= hypothesis.min_evidence -> :supported
      evidence_count == 0 -> :refuted
      true -> :inconclusive
    end
  end
end
