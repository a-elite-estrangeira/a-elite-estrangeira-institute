defmodule AEliteEstrangeira.BackpressureTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.Backpressure

  setup do
    Backpressure.reset(:all)
    :ok
  end

  test "named operations keep separate windows" do
    assert :ok = Backpressure.check(:session_alert)
    assert :ok = Backpressure.check(:dwb_monitoring)
    assert Backpressure.status(:session_alert).accepted_count == 1
    assert Backpressure.status(:dwb_monitoring).accepted_count == 1
  end

  test "shed carries retry_after_ms inside the window" do
    for _ <- 1..100, do: Backpressure.check(:session_alert)
    assert {:shed, retry_after_ms} = Backpressure.check(:session_alert)
    assert retry_after_ms > 0 and retry_after_ms <= 1_000
    assert Backpressure.status(:session_alert).shed_count == 1
  end

  test "status_all reports every operation" do
    Backpressure.check(:page)
    assert %{page: %{accepted_count: 1}} = Backpressure.status_all()
  end

  test "concurrent checks never overshoot the limit" do
    Backpressure.set_limit(:burst, 50)

    results =
      1..200
      |> Task.async_stream(fn _ -> Backpressure.check(:burst) end, max_concurrency: 20)
      |> Enum.map(fn {:ok, result} -> result end)

    assert Enum.count(results, &(&1 == :ok)) == 50
    assert Backpressure.status(:burst).accepted_count == 50
  end
end
