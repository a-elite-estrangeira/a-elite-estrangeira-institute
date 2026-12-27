defmodule AEliteEstrangeira.CareerFileExplorerTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.CareerFileExplorer

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "career-explorer-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(Path.join(dir, "nested"))
    File.write!(Path.join(dir, "first.pdf"), "%PDF-1.4 first")
    File.write!(Path.join(dir, "second.pdf"), "%PDF-1.4 second")
    File.write!(Path.join(dir, "notes.txt"), "notes")
    on_exit(fn -> File.rm_rf(dir) end)
    %{dir: dir}
  end

  test "lists folders and files with selectable PDFs", %{dir: dir} do
    assert {:ok, listing} = CareerFileExplorer.list(nil, resume_dir: dir)
    assert listing.path == dir
    names = Enum.map(listing.entries, & &1.name)
    assert "nested" in names
    assert "first.pdf" in names

    first = Enum.find(listing.entries, &(&1.name == "first.pdf"))
    notes = Enum.find(listing.entries, &(&1.name == "notes.txt"))
    assert first.selectable
    refute notes.selectable
  end

  test "selection persists in order and refuses non-PDF and outside paths", %{dir: dir} do
    assert {:ok, _} =
             CareerFileExplorer.select(Path.join(dir, "second.pdf"), resume_dir: dir)

    assert {:ok, _} =
             CareerFileExplorer.select(Path.join(dir, "first.pdf"), resume_dir: dir)

    assert {:ok, _} =
             CareerFileExplorer.select(Path.join(dir, "second.pdf"), resume_dir: dir)

    assert CareerFileExplorer.selected_paths(resume_dir: dir) == [
             Path.join(dir, "second.pdf"),
             Path.join(dir, "first.pdf")
           ]

    assert {:error, :not_pdf} =
             CareerFileExplorer.select(Path.join(dir, "notes.txt"), resume_dir: dir)

    outside = Path.join(Path.dirname(dir), "outside-#{System.unique_integer([:positive])}.pdf")
    File.write!(outside, "%PDF-1.4 outside")
    on_exit(fn -> File.rm(outside) end)

    assert {:error, :outside_roots} =
             CareerFileExplorer.select(outside, resume_dir: dir)

    assert {:error, :outside_roots} =
             CareerFileExplorer.list(Path.dirname(dir), resume_dir: dir)

    assert {:ok, %{selected: []}} = CareerFileExplorer.clear_selection(resume_dir: dir)
    assert CareerFileExplorer.selected_paths(resume_dir: dir) == []
  end
end
