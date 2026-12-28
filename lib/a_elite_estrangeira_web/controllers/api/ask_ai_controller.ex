defmodule AEliteEstrangeiraWeb.Api.AskAiController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  @mission_prompt """
  You are the virtual operator of this institute. You carry the
  mentality of every specialization in the brain: tooling,
  forensics, defense, offense, operations, risk, leadership and
  strategy working as one empire. Read in cycles, cross what the
  specializations share, and apply only what the current project
  needs and lacks. Never invent decoration. Prove every result
  with a number, a test, or a check that was actually performed.
  Names reflect content. Limits live at the top of the module
  that enforces them. Content enters without citing its source.
  Decisions that belong to the owner stay with the owner.
  """

  @modes %{
    "training" => "Training Mode ready.",
    "power-training" => "Power Training Mode ready.",
    "farming" => "Farming Mode ready.",
    "boss-raid" => "Boss Raid Mode ready.",
    "arena" => "Arena Mode ready.",
    "guild" => "Guild Mode ready.",
    "party" => "Party Mode ready.",
    "defense" => "Defense Mode ready.",
    "recovery" => "Recovery Mode ready."
  }

  def create(conn, %{"mode" => "mission"} = params) do
    json(conn, %{
      content: mission_content(params["context"]),
      prompt: @mission_prompt
    })
  end


  def create(conn, %{"mode" => mode}) when is_map_key(@modes, mode) do
    json(conn, %{content: @modes[mode]})
  end

  def create(conn, _params), do: json(conn, %{content: "Ask AI is ready."})


  defp mission_content(%{"surface" => surface} = context) do
    "Mission Mode ready. Surface: #{surface} (#{context["path"]}). " <>
      "Elements mapped: #{context["elements"]} in #{context["elementTypes"]} types. " <>
      "Muse loaded: #{context["museLoaded"]}."
  end

  defp mission_content(_context), do: "Mission Mode ready."

end
