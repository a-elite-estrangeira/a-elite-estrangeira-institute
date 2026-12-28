defmodule AEliteEstrangeira.Detection.CrossCheckTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Detection.CrossCheck

  test "processing normalizes hashes, deduplicates and drops invalid records" do
    processed =
      CrossCheck.process([
        %{process_hash: " ABC ", source: :cookies},
        %{"process_hash" => "abc", "source" => "domain_detect"},
        %{process_hash: "abc", source: :navigation_event},
        %{process_hash: "  ", source: :navigation_event},
        %{source: :navigation_event},
        "junk"
      ])

    assert processed.input == 6
    assert processed.duplicates == 1
    assert processed.invalid == 3
    assert length(processed.executions) == 2
    assert Enum.all?(processed.executions, &(&1.process_hash == "abc"))
  end

  test "blind spots use normalized processing before analysis" do
    assert CrossCheck.blind_spots([
             %{process_hash: " ABC ", source: :cookies},
             %{process_hash: "abc", source: "domain_detect"}
           ]) == ["abc"]

    assert CrossCheck.blind_spots([
             %{process_hash: " ABC ", source: :cookies},
             %{process_hash: "abc", source: :navigation_event}
           ]) == []
  end

  test "assessment declares gaps from invalid and unmapped records" do
    result =
      CrossCheck.assess([
        %{process_hash: "p1", source: :cookies},
        %{process_hash: "p1", source: "totally_unknown_source"},
        %{process_hash: "", source: :navigation_event}
      ])

    assert result.processes == 1
    assert result.processing.invalid == 1
    assert result.processing.unmapped == 1
    assert result.assessment.confidence == "low"
    assert result.assessment.judgment =~ "chances about even (50%"
    assert Enum.join(result.assessment.lines, "\n") =~ "could not be mapped"
  end

  test "clean assessment is probable with moderate confidence" do
    result =
      CrossCheck.assess([
        %{process_hash: "p1", source: :cookies},
        %{process_hash: "p1", source: :navigation_event}
      ])

    assert result.blind_spots == []
    assert result.assessment.term == "probable"
    assert result.assessment.confidence == "moderate"
  end
end
