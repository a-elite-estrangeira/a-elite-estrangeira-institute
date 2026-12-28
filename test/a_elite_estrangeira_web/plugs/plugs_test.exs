defmodule AEliteEstrangeiraWeb.Plugs.PlugsTest do
  use ExUnit.Case, async: true
  import Plug.Test
  alias AEliteEstrangeiraWeb.Plugs.{CspNonce, SharedClock, ThemeBoot}

  test "csp nonce fresh and assigned" do
    a = CspNonce.call(conn(:get, "/"), [])
    b = CspNonce.call(conn(:get, "/"), [])
    assert a.assigns.csp_nonce == a.private.csp_nonce
    assert a.assigns.csp_nonce != b.assigns.csp_nonce
  end

  test "shared clock anchor assigned with configured periods" do
    conn = SharedClock.call(conn(:get, "/"), [])
    assert conn.assigns.shared_clock_anchor_ms == conn.private.shared_clock_anchor_ms
    assert SharedClock.periods_ms() == [1_200, 2_400, 4_800, 5_700]
    assert SharedClock.scope_selector() =~ "[data-ask-ai-panel]"
    assert SharedClock.host_selector() =~ "[data-profile-banner]"

    assert SharedClock.paint_animation_names() == [
             "profile-outline-travel",
             "instituteGlassScan",
             "brand-fade-scan"
           ]

    assert SharedClock.sensor_js() =~ "getAnimations"
    assert SharedClock.sensor_js() =~ "aria-hidden"

    assert conn.assigns.shared_clock_meta ==
             SharedClock.meta_content(conn.assigns.shared_clock_anchor_ms)

    assert String.ends_with?(conn.assigns.shared_clock_meta, ":1200,2400,4800,5700")
    assert SharedClock.phase_ms(1_000, 5_800, 4_800) == 0
    assert SharedClock.animation_delay_ms(1_000, 900, 5_700) == -5_600
  end

  test "theme preference normalization" do
    assert ThemeBoot.preference("dark") == "dark"
    assert ThemeBoot.preference("light") == "light"
    assert ThemeBoot.preference("bad") == "dark"
    assert ThemeBoot.theme_class("light") == "light-theme"
    assert ThemeBoot.theme_class("system") == "dark-theme"
  end
end
