defmodule AEliteEstrangeira.Detection.FrequencyScore do
  @moduledoc false

  @common ~w(th he in er an re on at en nd ti es or te of ed is it al ar st to nt ng se ha as ou io le ve co me de hi ri ro ic ne ea ra ce li ch ll be ma si om ur)

  def score(value) when is_binary(value) do
    chars = value |> String.downcase() |> String.replace(~r/[^a-z]/, "")
    bigrams = for <<a, b <- chars>>, do: <<a, b>>
    if bigrams == [], do: 0.0, else: Enum.count(bigrams, &(&1 in @common)) / length(bigrams) * 35
  end
end
