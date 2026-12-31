defmodule AEliteEstrangeira.PersonalitySynthesizerClockTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.PersonalitySynthesizerClock

  test "twelve positions with opposite pairs" do
    assert length(PersonalitySynthesizerClock.positions()) == 12

    for entry <- PersonalitySynthesizerClock.positions() do
      assert PersonalitySynthesizerClock.at_hour(entry.opposite).opposite == entry.hour
    end
  end

  test "hour maps modulo twelve with zero becoming twelve" do
    assert PersonalitySynthesizerClock.position(0) == 12
    assert PersonalitySynthesizerClock.position(12) == 12
    assert PersonalitySynthesizerClock.position(13) == 1
    assert PersonalitySynthesizerClock.position(22) == 10
    assert PersonalitySynthesizerClock.at_hour(22).opposite == 4
  end

  test "current declares position, temperament, opposite and zone" do
    clock = PersonalitySynthesizerClock.current(~U[2026-12-31 01:00:00Z])
    assert clock.position == 10
    assert clock.opposite == 4
    assert clock.temperament =~ "assertive"
    assert clock.time_zone in ["America/Sao_Paulo", "UTC-3 declared"]
    assert PersonalitySynthesizerClock.line(~U[2026-12-31 01:00:00Z]) =~ "position 10"
  end
end
