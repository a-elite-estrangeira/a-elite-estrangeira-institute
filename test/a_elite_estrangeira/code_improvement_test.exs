defmodule AEliteEstrangeira.CodeImprovementTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.CodeImprovement
  alias AEliteEstrangeira.MissionHeartbeat

  defp tmp_root do
    root = Path.join(System.tmp_dir!(), "code-improvement-#{System.unique_integer([:positive])}")
    File.mkdir_p!(Path.join(root, "lib"))
    on_exit(fn -> File.rm_rf!(root) end)
    root
  end

  test "one small batch alters code, verifies parse, and declares the file" do
    root = tmp_root()
    file = Path.join(root, "lib/sample.ex")
    File.write!(file, "defmodule Sample do\n  def ready?(value), do: value != nil\nend\n")

    report = CodeImprovement.run(root, %{path: 2, specialization_station: 2})
    assert report.changed
    assert report.family == "nil_comparison"
    assert report.file == "lib/sample.ex"
    assert File.read!(file) =~ "not is_nil(value)"
    assert report.verify =~ "focused test owed"
  end

  test "clean rotation declares clean and changes nothing" do
    root = tmp_root()
    file = Path.join(root, "lib/sample.ex")
    content = "defmodule Sample do\n  def ready?(value), do: not is_nil(value)\nend\n"
    File.write!(file, content)

    report = CodeImprovement.run(root, %{path: 1, specialization_station: 1})
    assert report.changed == false
    assert report.detail =~ "declared clean"
    assert File.read!(file) == content
  end

  test "heartbeat improves code at the last pass of a path" do
    root = tmp_root()
    file = Path.join(root, "lib/sample.ex")
    File.write!(file, "defmodule Sample do\n  def ready?(value), do: value != nil\nend\n")
    name = :"mission_heartbeat_#{System.unique_integer([:positive])}"

    {:ok, pid} =
      MissionHeartbeat.start_link(
        name: name,
        root: root,
        interval_ms: nil,
        persist: false,
        improve: true,
        runner: fn action ->
          arm = AEliteEstrangeira.Microtask.arm(action)

          {:ok,
           %{
             action: action,
             ms: 0,
             phase: arm.phase,
             organ: arm.organ,
             detail: "fixed",
             predict: AEliteEstrangeira.Microtask.predict(action)
           }}
        end
      )

    on_exit(fn -> if Process.alive?(pid), do: GenServer.stop(pid) end)
    status = Enum.reduce(1..10, nil, fn _, _ -> MissionHeartbeat.tick(name) end)
    assert status.allowed == "read_only_plus_one_small_code_improvement_per_path"
    assert status.last_improvement.changed
    assert status.message =~ "Improvement:"
    assert status.message =~ "lib/sample.ex"
    assert File.read!(file) =~ "not is_nil(value)"
  end
end
