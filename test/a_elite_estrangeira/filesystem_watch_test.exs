defmodule AEliteEstrangeira.FilesystemWatchTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.FilesystemWatch

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "filesystem_watch_#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(Path.join(root, "workspace/goals"))
    File.mkdir_p!(Path.join(root, "memory/people"))
    File.mkdir_p!(Path.join(root, "config"))
    File.mkdir_p!(Path.join(root, "lib"))
    File.write!(Path.join(root, "AGENTS.md"), "agents\n")
    File.write!(Path.join(root, "MEMORY.md"), "memory\n")
    File.write!(Path.join(root, "SOUL.md"), "soul\n")
    File.write!(Path.join(root, "memory/people/INDEX.md"), "people\n")
    File.write!(Path.join(root, "config/home.yaml"), "# home\n")
    File.write!(Path.join(root, "config/runtime.exs"), "runtime config\n")
    File.write!(Path.join(root, "lib/code.ex"), "code\n")
    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root}
  end

  test "hash map covers the skeleton and declares what it does not watch", %{root: root} do
    files = FilesystemWatch.hash_map(root)

    assert files["AGENTS.md"] == FilesystemWatch.hash_content("agents\n")
    assert files["memory/people/INDEX.md"]
    assert files["config/home.yaml"]
    refute Map.has_key?(files, "config/runtime.exs")
    refute Map.has_key?(files, "lib/code.ex")
    refute Map.has_key?(files, "config/filesystem_watch_hashes.json")
  end

  test "hash ignores line ending style" do
    assert FilesystemWatch.hash_content("a\r\nb\r\n") ==
             FilesystemWatch.hash_content("a\nb\n")
  end

  test "diff declares created changed and removed" do
    previous = %{"a.md" => "1", "b.md" => "2", "c.md" => "3"}
    current = %{"a.md" => "1", "b.md" => "9", "d.md" => "4"}

    assert FilesystemWatch.diff(previous, current) == %{
             created: ["d.md"],
             changed: ["b.md"],
             removed: ["c.md"]
           }
  end

  test "boot writes the map and a later change is detected and recorded", %{root: root} do
    test_pid = self()

    runner = fn "log_event", payload, _timeout ->
      send(test_pid, {:log_event, payload})
      {:ok, %{"ok" => true}}
    end

    name = :"filesystem_watch_#{System.unique_integer([:positive])}"

    {:ok, pid} =
      FilesystemWatch.start_link(
        name: name,
        root: root,
        interval_ms: nil,
        runner: runner
      )

    status = FilesystemWatch.scan(name)
    assert status.state == "watching"
    assert status.watched >= 5
    assert status.divergences == []
    assert {:ok, map} = FilesystemWatch.read_map(root)
    assert map["MEMORY.md"] == FilesystemWatch.hash_content("memory\n")

    File.write!(Path.join(root, "MEMORY.md"), "memory changed\n")
    File.write!(Path.join(root, "workspace/goals/new.md"), "new\n")
    File.rm!(Path.join(root, "SOUL.md"))

    status = FilesystemWatch.scan(name)
    assert status.changes.changed == ["MEMORY.md"]
    assert status.changes.created == ["workspace/goals/new.md"]
    assert status.changes.removed == ["SOUL.md"]
    assert "MEMORY.md" in status.divergences

    assert status.divergence_hashes["MEMORY.md"] ==
             String.slice(FilesystemWatch.hash_content("memory changed\n"), 0, 12)

    assert_receive {:log_event, payload}, 1_000
    assert payload.event_type == "skeleton_change"
    assert payload.changed == ["MEMORY.md"]

    File.write!(Path.join(root, "MEMORY.md"), "memory\n")
    status = FilesystemWatch.scan(name)
    assert status.changes.changed == ["MEMORY.md"]
    assert {:ok, restored} = FilesystemWatch.read_map(root)
    assert restored["MEMORY.md"] == FilesystemWatch.hash_content("memory\n")

    GenServer.stop(pid)
  end
end
