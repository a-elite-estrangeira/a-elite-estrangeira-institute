defmodule AEliteEstrangeira.EtsRegistryCallersTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.{Backpressure, EtsRegistry}

  setup do
    _ = EtsRegistry.reset(EtsRegistry)
    :ok
  end

  test "backpressure mirrors accepted and shed counters to ETS" do
    Backpressure.set_limit(:ets_test_op, 1)
    assert :ok = Backpressure.check(:ets_test_op)
    assert {:shed, _} = Backpressure.check(:ets_test_op)
    assert EtsRegistry.count(EtsRegistry, "backpressure:ets_test_op:accepted") == 1
    assert EtsRegistry.count(EtsRegistry, "backpressure:ets_test_op:shed") == 1
    Backpressure.reset(:ets_test_op)
  end
end
