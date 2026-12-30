defmodule AEliteEstrangeira.SkeletonStoreTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.SkeletonStore

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "skeleton-store-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(Path.join(root, "workspace"))
    File.write!(Path.join(root, "AGENTS.md"), "# AGENTS.md\n")
    File.write!(Path.join(root, "MEMORY.md"), "# MEMORY.md\n\n## Facts\n\n- Existing fact.\n")
    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root}
  end

  test "append_memory is governed, deduplicated and logged", %{root: root} do
    assert {:ok, %{added: true}} =
             SkeletonStore.append_memory("Facts", "New governed fact.", root: root)

    assert {:ok, %{added: false}} =
             SkeletonStore.append_memory("Facts", "New governed fact.", root: root)

    assert {:error, _} =
             SkeletonStore.append_memory("Facts", "token=abc123", root: root)

    assert File.read!(Path.join(root, "MEMORY.md")) =~ "New governed fact."
    assert [_daily] = File.ls!(Path.join(root, "memory/log"))
  end

  test "hooks save, list, state and delete", %{root: root} do
    event = %{"objective" => "Test objective", "marker" => "[CONTINUE]", "maxCycles" => 3}
    assert {:ok, _} = SkeletonStore.save_hook(event, root: root)

    assert [%{"objective" => "Test objective", "name" => "test-objective", "family" => "surface"}] =
             SkeletonStore.list_hooks(root)

    assert File.regular?(
             Path.join([root, "hooks", "definitions", "surface", "test-objective.json"])
           )

    assert {:ok, %{saved: true}} = SkeletonStore.save_hook_state(event, root: root)
    assert SkeletonStore.read_hook_state(root)["objective"] == "Test objective"
    assert {:ok, %{saved: false}} = SkeletonStore.save_hook_state(nil, root: root)
    assert SkeletonStore.read_hook_state(root) == nil
    assert {:ok, %{removed: true}} = SkeletonStore.delete_hook("Test objective", root: root)
    assert SkeletonStore.list_hooks(root) == []
  end

  test "create_goal makes the full goal house once", %{root: root} do
    assert {:ok, %{slug: "test-goal", created: true}} =
             SkeletonStore.create_goal("Test goal", "Prove the house.", root: root)

    assert {:ok, %{created: false}} =
             SkeletonStore.create_goal("Test goal", "Prove the house.", root: root)

    base = Path.join([root, "workspace", "goals", "test-goal"])
    assert File.read!(Path.join(base, "GOAL.md")) =~ "Prove the house."

    for sub <- ~w(files hidden_files briefs crons references) do
      assert File.dir?(Path.join(base, sub))
    end
  end
end
