defmodule AEliteEstrangeiraWeb.SlaMarksTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeiraWeb.SlaMarks

  test "the server owns the globals other generated scripts read" do
    config = SlaMarks.config()
    assert config["firstFrameGlobal"] == "__sla_first_frame"
    assert config["firstHeartbeatGlobal"] == "__sla_first_heartbeat"
    assert config["backoffGlobal"] == "__eliteBackoff"

    js = SlaMarks.js()
    assert js =~ "__sla_first_frame"
    assert js =~ "__sla_first_heartbeat"
    assert js =~ "__eliteBackoff"
    refute js =~ "__ELITE_CONFIG__"
  end

  test "retry decision is only the retry status below the attempt ceiling" do
    assert SlaMarks.retry?(429, 0)
    assert SlaMarks.retry?(429, 4)
    refute SlaMarks.retry?(429, 5)
    refute SlaMarks.retry?(200, 0)
    refute SlaMarks.retry?(500, 0)
  end

  test "backoff base doubles from one second and caps at thirty" do
    assert SlaMarks.base_delay_ms(0) == 1000
    assert SlaMarks.base_delay_ms(1) == 2000
    assert SlaMarks.base_delay_ms(4) == 16000
    assert SlaMarks.base_delay_ms(5) == 30000
    assert SlaMarks.base_delay_ms(10) == 30000
  end

  test "wait is the jittered half-to-full base unless Retry-After is longer" do
    assert SlaMarks.wait_ms(0, 0, 0.0) == 500.0
    assert SlaMarks.wait_ms(0, 0, 1.0) == 1000.0
    assert SlaMarks.wait_ms(0, 2, 0.5) == 3000.0
    assert SlaMarks.wait_ms(10, 0, 0.0) == 10_000
  end

  test "data URI carries exactly the generated JavaScript" do
    assert "data:text/javascript;base64," <> encoded = SlaMarks.data_uri()
    assert Base.decode64!(encoded) == SlaMarks.js()
  end
end
