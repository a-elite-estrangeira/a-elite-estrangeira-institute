defmodule AEliteEstrangeira.CareerResumeTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.CareerResume

  @date ~D[2026-12-27]

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "career-resume-test-#{System.unique_integer([:positive])}"
      )

    on_exit(fn -> File.rm_rf(dir) end)
    %{dir: dir}
  end

  test "generate writes two distinct valid pdf resumes with metadata", %{dir: dir} do
    assert {:ok, generated} = CareerResume.generate(dir: dir, date: @date)
    assert generated.dir == dir
    assert [full, lean] = generated.resumes

    assert full.variant == "full"
    assert full.name == "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf"
    assert lean.variant == "lean"
    assert lean.name == "kaua-silbershlach-parodes-resume-lean-2026-12-27.pdf"

    for meta <- [full, lean] do
      assert meta.path == Path.join(dir, meta.name)
      content = File.read!(meta.path)
      assert String.starts_with?(content, "%PDF-1.4")
      assert content =~ "%%EOF"
      assert content =~ "xref"
      assert meta.size == byte_size(content)
      assert meta.sha256 == :crypto.hash(:sha256, content) |> Base.encode16(case: :lower)
      assert content =~ "Silbershlach Parodes"
      assert content =~ "Cyber Adversary Intelligence Architect"
      assert content =~ "President, A Elite Estrangeira Institute"
      assert content =~ "105 types"
      assert content =~ "18 families"
      assert content =~ "9 axes"
    end

    full_content = File.read!(full.path)
    lean_content = File.read!(lean.path)
    assert full_content != lean_content
    assert full.size > lean.size
    assert lean_content =~ "/Count 1"
    assert full_content =~ "Planning and Direction"
    assert full_content =~ "Dissemination"
    assert full_content =~ "ring supports the next advance"
    assert full_content =~ "checkpoint by checkpoint"
  end

  test "resumes claim no invented credential and name no course source" do
    for variant <- [:full, :lean] do
      text = CareerResume.pdf(variant, @date) |> String.downcase()

      for forbidden <- ["certified", "certification", "degree", "diploma", "years of experience"] do
        refute text =~ forbidden
      end

      refute text =~ "sans"
      assert text =~ "affiliation"
    end
  end

  test "existing returns latest metadata per variant and empty when none", %{dir: dir} do
    assert CareerResume.existing(dir: dir) == []

    assert {:ok, _generated} = CareerResume.generate(dir: dir, date: @date)
    assert {:ok, _generated} = CareerResume.generate(dir: dir, date: ~D[2026-12-28])

    assert [full, lean] = CareerResume.existing(dir: dir)
    assert full.name == "kaua-silbershlach-parodes-resume-full-2026-12-28.pdf"
    assert lean.name == "kaua-silbershlach-parodes-resume-lean-2026-12-28.pdf"
    assert full.size > 0
    assert String.length(full.sha256) == 64
  end

  test "default dir is under Downloads in the user home" do
    assert CareerResume.default_dir() ==
             Path.join([System.user_home!(), "Downloads", "A Elite Estrangeira Resumes"])
  end

  test "parse_state extracts attached pdf filenames deduped" do
    names = [
      "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf",
      "Download kaua-silbershlach-parodes-resume-lean-2026-12-27.pdf",
      "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf",
      "Kaua-Silbershlach-Parodes-Resume-Full-2026-12-27.PDF",
      "Experience",
      "Add media",
      "notes.txt",
      nil
    ]

    assert CareerResume.parse_state(names) == [
             "kaua-silbershlach-parodes-resume-full-2026-12-27.pdf",
             "kaua-silbershlach-parodes-resume-lean-2026-12-27.pdf"
           ]

    assert CareerResume.parse_state([]) == []
    assert CareerResume.parse_state(nil) == []
  end
end
