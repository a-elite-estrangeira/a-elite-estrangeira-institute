defmodule AEliteEstrangeira.RunningStatsTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.RunningStats

  test "welford mean and variance match batch calculation" do
    stats = Enum.reduce([2, 4, 4, 4, 5, 5, 7, 9], RunningStats.new(), &RunningStats.push(&2, &1))
    assert stats.count == 8
    assert_in_delta stats.mean, 5.0, 0.001
    assert_in_delta RunningStats.variance(stats), 4.571, 0.001
  end

  test "ring buffer keeps only the recent window" do
    stats = Enum.reduce(1..10, RunningStats.new(3), &RunningStats.push(&2, &1))
    assert RunningStats.recent(stats) == [8, 9, 10]
    assert stats.window_size == 3
    assert stats.count == 10
  end
end
