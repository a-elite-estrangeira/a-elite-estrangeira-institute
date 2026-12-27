defmodule AEliteEstrangeira.SessionStateTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.SessionState

  test "put merges and get rejects empty values" do
    SessionState.put(%{mode: "training", empty: "", off: false, none: nil})
    state = SessionState.get()
    assert state[:mode] == "training"
    refute Map.has_key?(state, :empty)
    refute Map.has_key?(state, :off)
    refute Map.has_key?(state, :none)
  end
end
