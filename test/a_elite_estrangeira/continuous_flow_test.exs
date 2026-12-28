defmodule AEliteEstrangeira.ContinuousFlowTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.Detection.{EventAggregate, SpillQueue}
  alias AEliteEstrangeira.SurfaceBackend

  test "spill drain keeps the ring when delivery fails and removes it on success" do
    dir = Path.join(System.tmp_dir!(), "spill-#{System.unique_integer([:positive])}")
    assert {:ok, _name} = SpillQueue.enqueue(dir, "payload")
    assert [{:error, :down}] = SpillQueue.drain(dir, fn _ -> {:error, :down} end)
    assert [_kept] = File.ls!(dir)
    assert [:ok] = SpillQueue.drain(dir, fn _ -> :ok end)
    assert [] = File.ls!(dir)
    File.rmdir(dir)
  end

  test "repetition window is exact at the boundary" do
    assert EventAggregate.repetition([0, 5, 10], 3, 10).triggered
    refute EventAggregate.repetition([0, 5, 11], 3, 10).triggered
    refute EventAggregate.repetition([], 1, 10).triggered
  end

  test "surface snapshot dies with its surface" do
    pid = spawn(fn -> Process.sleep(:infinity) end)
    :ok = SurfaceBackend.register(:continuous_flow_probe, pid)
    SurfaceBackend.put_snapshot(:continuous_flow_probe, %{state: "open"})
    assert %{state: "open"} = SurfaceBackend.snapshot(:continuous_flow_probe)
    Process.exit(pid, :kill)
    Process.sleep(50)
    refute SurfaceBackend.surface_open?(:continuous_flow_probe)
    assert SurfaceBackend.snapshot(:continuous_flow_probe) == nil
  end
end
