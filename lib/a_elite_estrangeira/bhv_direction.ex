defmodule AEliteEstrangeira.BhvDirection do
  @moduledoc false

  @known "Telegram surface opens inside BhV"
  @default_to_discover "Which conversations need a reply or follow-up today?"

  def direction(objective \\ nil) do
    objective
    |> to_string()
    |> String.split()
    |> Enum.join(" ")
    |> String.slice(0, 160)
    |> case do
      "" ->
        %{
          known: @known,
          to_discover: @default_to_discover,
          check: "ready to collect, default direction"
        }

      value ->
        %{known: @known, to_discover: value, check: "ready to collect"}
    end
  end
end
