defmodule AEliteEstrangeira.HookWatcherTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.HookWatcher

  setup do
    root = Path.join(System.tmp_dir!(), "hook-watcher-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "hooks/definitions/watch"))
    declaration = %{"id" => "test-watch", "enabled" => true, "detector" => "filesystem-divergence"}

    File.write!(
      Path.join(root, "hooks/definitions/watch/test-watch.json"),
      Jason.encode!(declaration)
    )

    on_exit(fn -> File.rm_rf!(root) end)
    {:ok, root: root, declaration: declaration}
  end

  test "silent, silent, wake, archive", %{root: root, declaration: declaration} do
    assert [%{"id" => "test-watch"}] = HookWatcher.declarations(root)

    first = HookWatcher.poll(root, declaration, detector: fn -> %{"divergences" => []} end)
    assert first.decision == "silent"
    assert first.reason == "first observation"

    second = HookWatcher.poll(root, declaration, detector: fn -> %{"divergences" => []} end)
    assert second.decision == "silent"

    third =
      HookWatcher.poll(root, declaration, detector: fn -> %{"divergences" => ["a.md"]} end)

    assert third.decision == "wake"
    assert File.exists?(Path.join(root, "hooks/state/test-watch.json"))
    assert File.exists?(Path.join(root, "hooks/logs/test-watch.jsonl"))

    assert {:ok, archived} = HookWatcher.remove(root, "test-watch")
    assert File.exists?(archived)
    refute File.exists?(Path.join(root, "hooks/definitions/watch/test-watch.json"))
    refute File.exists?(Path.join(root, "hooks/state/test-watch.json"))
    refute File.exists?(Path.join(root, "hooks/logs/test-watch.jsonl"))
  end

  test "dry run writes nothing", %{root: root, declaration: declaration} do
    result =
      HookWatcher.poll(root, declaration,
        detector: fn -> %{"divergences" => ["a.md"]} end,
        dry_run: true
      )

    assert result.dry_run
    refute File.exists?(Path.join(root, "hooks/state/test-watch.json"))
    refute File.exists?(Path.join(root, "hooks/logs/test-watch.jsonl"))
  end
end
