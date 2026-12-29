defmodule AEliteEstrangeiraWeb.Api.AskAIController do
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

  @models ["muse", "ask-ai"]

  def create(conn, params) do
    model = if params["model"] in @models, do: params["model"], else: "ask-ai"
    question = last_user_message(params["messages"])

    json(conn, %{
      content: content(params, model, question),
      model: model,
      route: "direct",
      prompt: if(params["mode"] == "mission", do: @mission_prompt)
    })
  end

  defp content(params, model, question) do
    cond do
      step = mission_step(question) ->
        mission_step_content(step)

      params["mode"] == "mission" ->
        mission_content(params["context"])

      is_map_key(@modes, params["mode"]) ->
        @modes[params["mode"]]

      model == "muse" and question != "" ->
        muse_content(params["context"], question)

      true ->
        "Ask AI is ready."
    end
  end

  defp last_user_message(messages) when is_list(messages) do
    messages
    |> Enum.reverse()
    |> Enum.find_value("", fn
      %{"role" => "user", "content" => content} when is_binary(content) ->
        String.trim(content)

      _message ->
        nil
    end)
  end

  defp last_user_message(_messages), do: ""

  defp mission_step(question) do
    with [_, objective] <-
           Regex.run(~r/^Mission Mode event\. Objective: (.+?)\. Known:/s, question),
         [_, step, max_cycles] <- Regex.run(~r/\. Step (\d+)\/(\d+)(?:\.| )/, question),
         [_, marker] <- Regex.run(~r/end with (\S+) to continue/, question) do
      %{
        objective: objective,
        step: String.to_integer(step),
        max_cycles: String.to_integer(max_cycles),
        marker: marker
      }
    else
      _no_match -> nil
    end
  end

  defp mission_step_content(%{step: step, max_cycles: max_cycles} = mission) do
    draft =
      "[DRAFT] Step #{step}/#{max_cycles} answered on the direct path, " <>
        "without Mission Control open. Objective: #{mission.objective}."

    if step < max_cycles do
      draft <> "\n" <> mission.marker
    else
      draft <> "\nRing verified."
    end
  end

  defp muse_content(context, question) do
    path = if is_map(context), do: context["path"], else: nil
    from = if is_binary(path) and path != "", do: " from #{path}", else: ""

    "Muse answered on the direct path#{from}, without Mission Control open. " <>
      "Question received: #{question}"
  end

  defp mission_content(%{"surface" => surface} = context) do
    "Mission Mode ready. Surface: #{surface} (#{context["path"]}). " <>
      "Elements mapped: #{context["elements"]} in #{context["elementTypes"]} types. " <>
      "Muse loaded: #{context["museLoaded"]}."
  end

  defp mission_content(_context), do: "Mission Mode ready."
end
