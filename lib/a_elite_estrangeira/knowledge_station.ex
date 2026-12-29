defmodule AEliteEstrangeira.KnowledgeStation do
  @moduledoc false

  use Agent

  alias AEliteEstrangeira.OperatorCommand

  def start_link(_opts \\ []) do
    Agent.start_link(fn -> %{} end, name: __MODULE__)
  end

  def detail(station, phase) when is_integer(station) and is_binary(phase) do
    case cached(station, phase) do
      nil -> fetch(station, phase)
      detail -> detail
    end
  rescue
    _ -> nil
  catch
    :exit, _ -> nil
  end

  def detail(_station, _phase), do: nil

  defp cached(station, phase) do
    Agent.get(__MODULE__, &Map.get(&1, {station, phase}))
  catch
    :exit, _ -> nil
  end

  defp fetch(station, phase) do
    case OperatorCommand.run(
           "knowledge_station",
           %{"station" => station, "phase" => phase},
           20_000
         ) do
      {:ok, %{"ok" => true} = result} ->
        detail =
          "database station #{result["course_code"]} family #{result["family_code"]}, " <>
            "#{result["page_count"]} pages, #{result["checkpoint_count"]} checkpoints, " <>
            "#{result["pages_read"]} pages read, #{result["reading_state"]}; " <>
            "terms for #{phase}: #{result["terms"]}; " <>
            "catalog #{result["total_courses"]} courses #{result["total_pages"]} pages, " <>
            "queried in #{result["elapsed_ms"]} ms, cached for this path"

        Agent.update(__MODULE__, &Map.put(&1, {station, phase}, detail))
        detail

      _ ->
        nil
    end
  rescue
    _ -> nil
  catch
    :exit, _ -> nil
  end
end
