defmodule AEliteEstrangeira.Detection.PhasesTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Detection.Phases

  test "planning states known, seeking and limits without naming a source" do
    lines = Phases.planning_lines()
    text = Enum.join(lines, "\n")
    assert text =~ "Known:"
    assert text =~ "Seeking:"
    assert text =~ "Limits:"
    assert text =~ "contents are not inspected"
  end

  test "collection is complete only when nothing was skipped" do
    assert Phases.collection(3, %{}).complete
    incomplete = Phases.collection(3, %{large: 1, unreadable: 2})
    refute incomplete.complete
    assert incomplete.skipped_total == 3
    assert Enum.join(incomplete.gaps, " ") =~ "size limit"
    assert Enum.join(incomplete.gaps, " ") =~ "could not be read"
  end

  test "processing normalizes, classifies, deduplicates and drops invalid records" do
    processed =
      Phases.process_files([
        %{path: "Sub\\Cookies.LOG", name: "Cookies.LOG", size: 10, lines: 2, mtime: 1},
        %{path: "sub/cookies.log", name: "cookies.log", size: 10, lines: 2, mtime: 1},
        %{path: "history.txt", name: "history.txt", size: 5, lines: 1, mtime: 1},
        %{path: "", size: 5, lines: 1},
        %{path: "bad.log", size: -1, lines: 1},
        "junk"
      ])

    assert processed.input == 6
    assert processed.duplicates == 1
    assert processed.invalid == 3
    assert Enum.map(processed.files, & &1.type) == ["Cookies", "History"]
    assert hd(processed.files).normalized_path == "sub/cookies.log"
  end

  test "analysis verification rechecks totals against processed files" do
    processed =
      Phases.process_files([
        %{path: "cookies.log", size: 10, lines: 2},
        %{path: "history.log", size: 5, lines: 1}
      ])

    detection = [
      %{type: "Cookies", severity: "critical", files: 1, lines: 2},
      %{type: "History", severity: "low", files: 1, lines: 1}
    ]

    analytics = %{types: 2, critical_types: 1}
    assert Phases.verify_analysis(processed.files, detection, analytics).verified

    tampered = [%{hd(detection) | lines: 99} | tl(detection)]
    refute Phases.verify_analysis(processed.files, tampered, analytics).verified
    refute Phases.verify_analysis(processed.files, detection, nil).verified

    refute Phases.verify_analysis(processed.files, detection, %{types: 9, critical_types: 1}).verified
  end

  test "gate requires complete collection and verified analysis" do
    complete = Phases.collection(1, %{})
    incomplete = Phases.collection(1, %{deadline: 1})
    verified = %{verified: true, mismatches: []}
    unverified = %{verified: false, mismatches: ["analysis was not verified."]}

    assert Phases.gate(complete, verified) == :ok
    assert {:error, _} = Phases.gate(incomplete, verified)
    assert {:error, _} = Phases.gate(complete, unverified)
    assert {:error, _} = Phases.gate(nil, nil)
  end

  test "assessment uses the estimative scale with range, timeframe and separate confidence" do
    detection = [%{type: "Cookies", severity: "critical", files: 1, lines: 2}]

    strong =
      Phases.scan_assessment(detection, Phases.collection(1, %{}), %{
        verified: true,
        mismatches: []
      })

    assert strong.term == "probable"
    assert strong.judgment =~ "probable (75%, give or take about 12%)"
    assert strong.judgment =~ "at the time of this scan"
    assert strong.confidence == "moderate"
    assert Enum.join(strong.lines, "\n") =~ "Not impacted: not assessed"

    weak = Phases.scan_assessment(detection, nil, nil, :input)
    assert weak.term == "chances about even"
    assert weak.judgment =~ "50%, give or take about 10%"
    assert weak.confidence == "low"
    assert Enum.join(weak.lines, "\n") =~ "not checked against a collection"
  end

  test "negative result states what was searched" do
    assessment =
      Phases.scan_assessment([], Phases.collection(0, %{}), %{verified: true, mismatches: []})

    assert Enum.join(assessment.lines, "\n") =~ "searched .log and .txt file names"
    assert assessment.judgment =~ "no listed type is present"
  end

  test "incremental accumulator matches whole-list processing ring by ring" do
    files = [
      %{path: "a/cookies.log", lines: 3, size: 10},
      %{path: "a/cookies.log", lines: 3, size: 10},
      %{path: "b/history.txt", lines: 1, size: 5},
      %{bad: true}
    ]

    incremental =
      files
      |> Enum.reduce(Phases.process_init(), &Phases.process_add(&2, &1))
      |> Phases.process_finalize()

    assert incremental == Phases.process_files(files)
    assert incremental.duplicates == 1
    assert incremental.invalid == 1
  end
end
