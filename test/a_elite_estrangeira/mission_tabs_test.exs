defmodule AEliteEstrangeira.MissionTabsTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.MissionTabs

  setup do
    name = :"mission_tabs_#{System.unique_integer([:positive])}"
    start_supervised!({MissionTabs, name: name})
    %{server: name}
  end

  defp open_five(server) do
    for slot <- 1..4 do
      {:ok, tab} =
        MissionTabs.open_tab("external-#{slot}", :external,
          server: server,
          url: "https://muse.ai",
          now_ms: slot
        )

      assert tab.slot == slot
      assert tab.core == MissionTabs.core()
      assert tab.session == MissionTabs.session()
    end

    {:ok, internal} =
      MissionTabs.open_tab("internal", :internal, server: server, url: "https://muse.ai")

    assert internal.slot == 1
    MissionTabs.tabs(server: server)
  end

  test "four external plus one internal converge on one core and session", %{server: server} do
    tabs = open_five(server)
    assert length(tabs) == 5

    assert Enum.map(tabs, & &1.id) == [
             "external-1",
             "external-2",
             "external-3",
             "external-4",
             "internal"
           ]

    assert tabs |> Enum.map(& &1.core) |> Enum.uniq() == [MissionTabs.core()]
    assert tabs |> Enum.map(& &1.session) |> Enum.uniq() == [MissionTabs.session()]

    assert {:error, :kind_full} = MissionTabs.open_tab("external-5", :external, server: server)
    assert {:error, :kind_full} = MissionTabs.open_tab("internal-2", :internal, server: server)
    assert length(MissionTabs.tabs(server: server)) == 5
  end

  test "autostart launches four external plus one internal together on boot" do
    name = :"mission_tabs_boot_#{System.unique_integer([:positive])}"

    start_supervised!(%{
      id: name,
      start: {MissionTabs, :start_link, [[name: name, autostart: true, now_ms: 42]]}
    })

    tabs = MissionTabs.tabs(server: name)

    assert Enum.map(tabs, &{&1.id, &1.kind, &1.slot}) == [
             {"external-1", :external, 1},
             {"external-2", :external, 2},
             {"external-3", :external, 3},
             {"external-4", :external, 4},
             {"internal", :internal, 1}
           ]

    assert Enum.all?(
             tabs,
             &(&1.core == MissionTabs.core() and &1.session == MissionTabs.session() and
                 &1.url == MissionTabs.boot_url() and &1.opened_at_ms == 42)
           )

    snapshot = MissionTabs.snapshot(server: name, now_ms: 42)
    assert snapshot.external_count == 4
    assert snapshot.internal_count == 1
    assert snapshot.launched_on_boot == true
    assert length(snapshot.layout) == 5

    assert {:error, :kind_full} = MissionTabs.open_tab("external-5", :external, server: name)
    assert {:error, :kind_full} = MissionTabs.open_tab("internal-2", :internal, server: name)

    assert {:ok, notice} = MissionTabs.broadcast_emergency("EMERGENCY STOP", server: name)
    assert notice.external_recipients == 4
    assert notice.internal_recipients == 1
  end

  test "without autostart the core starts empty and declares it", %{server: server} do
    assert MissionTabs.tabs(server: server) == []
    snapshot = MissionTabs.snapshot(server: server)
    assert snapshot.external_count == 0
    assert snapshot.internal_count == 0
    assert snapshot.launched_on_boot == false
  end

  test "a tab claiming another core or session is rejected, never a second browser", %{
    server: server
  } do
    assert {:error, :core_mismatch} =
             MissionTabs.open_tab("external-1", :external, server: server, core: "other")

    assert {:error, :session_mismatch} =
             MissionTabs.open_tab("external-1", :external, server: server, session: "other")

    assert MissionTabs.tabs(server: server) == []
  end

  test "reopening the same chat converges instead of duplicating, and it can move sides", %{
    server: server
  } do
    {:ok, first} = MissionTabs.open_tab("chat-a", :external, server: server, now_ms: 10)
    {:ok, again} = MissionTabs.open_tab("chat-a", :external, server: server, now_ms: 20)
    assert again.slot == first.slot
    assert again.opened_at_ms == 10
    assert again.last_seen_ms == 20
    assert length(MissionTabs.tabs(server: server)) == 1

    {:ok, moved} = MissionTabs.open_tab("chat-a", :internal, server: server, now_ms: 30)
    assert moved.kind == :internal
    assert moved.core == first.core
    assert moved.session == first.session
    assert [%{id: "chat-a", kind: :internal}] = MissionTabs.tabs(server: server)

    assert :ok = MissionTabs.close_tab("chat-a", server: server)
    assert {:error, :not_found} = MissionTabs.close_tab("chat-a", server: server)
  end

  test "ping-pong alternates between chats on the workspace clock", %{server: server} do
    open_five(server)

    {:ok, hops} =
      MissionTabs.ping_pong("external-1", "internal", "ping", 3,
        server: server,
        now_ms: 4_000,
        wall: "2026-12-29T09:00:00Z"
      )

    assert length(hops) == 6

    assert Enum.map(hops, &{&1.from, &1.to}) == [
             {"external-1", "internal"},
             {"internal", "external-1"},
             {"external-1", "internal"},
             {"internal", "external-1"},
             {"external-1", "internal"},
             {"internal", "external-1"}
           ]

    assert Enum.map(hops, & &1.seq) == [1, 2, 3, 4, 5, 6]
    assert Enum.all?(hops, &(&1.core == MissionTabs.core() and &1.at_ms == 4_000))
    assert MissionTabs.hops(server: server) == hops
  end

  test "relay rejects unknown, same, empty and consecutive duplicate hops", %{server: server} do
    open_five(server)

    assert {:error, :unknown_from_tab} =
             MissionTabs.relay("ghost", "internal", "hi", server: server)

    assert {:error, :unknown_to_tab} =
             MissionTabs.relay("internal", "ghost", "hi", server: server)

    assert {:error, :same_tab} = MissionTabs.relay("internal", "internal", "hi", server: server)

    assert {:error, :empty_text} =
             MissionTabs.relay("internal", "external-1", "  ", server: server)

    {:ok, _hop} = MissionTabs.relay("internal", "external-1", "hi", server: server)

    assert {:error, :duplicate_hop} =
             MissionTabs.relay("internal", "external-1", "hi", server: server)

    {:ok, _hop} = MissionTabs.relay("external-1", "internal", "hi", server: server)
  end

  test "grid layout keeps five equal cells inside the viewport without overlap", %{server: server} do
    tabs = open_five(server)
    {:ok, cells} = MissionTabs.layout(tabs, 1920, 1080, 8)

    assert length(cells) == 5
    assert cells |> Enum.map(& &1.width) |> Enum.uniq() |> length() == 1
    assert cells |> Enum.map(& &1.height) |> Enum.uniq() |> length() == 1

    for cell <- cells do
      assert cell.x >= 0 and cell.y >= 0
      assert cell.x + cell.width <= 1920
      assert cell.y + cell.height <= 1080
      assert cell.width > 0 and cell.height > 0
    end

    for a <- cells, b <- cells, a.index < b.index do
      overlap? =
        a.x < b.x + b.width and b.x < a.x + a.width and a.y < b.y + b.height and
          b.y < a.y + a.height

      refute overlap?
    end

    assert {:error, :invalid_viewport} = MissionTabs.layout(tabs, 0, 1080)
    assert {:ok, []} = MissionTabs.layout([], 1920, 1080)
  end

  test "grid layout adapts columns to the viewport shape", %{server: server} do
    tabs = open_five(server)
    {:ok, wide} = MissionTabs.layout(tabs, 1920, 1080)
    {:ok, tall} = MissionTabs.layout(tabs, 720, 1280)
    assert wide |> Enum.map(& &1.col) |> Enum.max() == 2
    assert tall |> Enum.map(& &1.col) |> Enum.max() < 2
  end

  test "split layout puts four external screens in the four corners", %{server: server} do
    tabs = open_five(server) |> Enum.filter(&(&1.kind == :external))
    {:ok, cells} = MissionTabs.layout(tabs, 1920, 1080, 0)

    assert Enum.map(cells, &{&1.x, &1.y, &1.width, &1.height}) == [
             {0.0, 0.0, 960.0, 540.0},
             {960.0, 0.0, 960.0, 540.0},
             {0.0, 540.0, 960.0, 540.0},
             {960.0, 540.0, 960.0, 540.0}
           ]
  end

  test "dance phases share one clock and rotate together", %{server: server} do
    tabs = open_five(server)
    dance = MissionTabs.dance(tabs, 1_000, 4_000)
    assert dance.phase == 0.25
    assert Enum.map(dance.tabs, & &1.offset) == [0.0, 0.2, 0.4, 0.6, 0.8]

    later = MissionTabs.dance(tabs, 1_000 + 4_000, 4_000)
    assert Enum.map(later.tabs, & &1.phase) == Enum.map(dance.tabs, & &1.phase)

    stepped = MissionTabs.dance(tabs, 1_000 + 800, 4_000)

    for index <- 0..3 do
      assert_in_delta Enum.at(stepped.tabs, index).phase,
                      Enum.at(dance.tabs, index + 1).phase,
                      1.0e-9
    end
  end

  test "emergency notice is recorded for every tab on the one core", %{server: server} do
    open_five(server)
    assert {:ok, notice} = MissionTabs.broadcast_emergency("EMERGENCY STOP", server: server)
    assert notice.external_recipients == 4
    assert notice.internal_recipients == 1
    assert length(notice.recipients) == 5
    assert Enum.all?(notice.recipients, &(&1.delivery == "notice_recorded_for_tab"))
    assert MissionTabs.snapshot(server: server).emergency.seq == notice.seq
  end

  test "pre-stop and stop notices are recorded for every boot tab in order" do
    name = :"mission_tabs_notice_#{System.unique_integer([:positive])}"

    start_supervised!(%{
      id: name,
      start: {MissionTabs, :start_link, [[name: name, autostart: true, now_ms: 7]]}
    })

    assert {:ok, warning} =
             MissionTabs.broadcast_notice("pre_stop", "PRE-STOP WARNING", server: name)

    assert {:ok, stopped} =
             MissionTabs.broadcast_notice("emergency_stop", "EMERGENCY STOP", server: name)

    assert warning.external_recipients == 4
    assert warning.internal_recipients == 1
    assert stopped.seq == warning.seq + 1

    assert Enum.map(MissionTabs.notices(server: name), & &1.kind) == [
             "pre_stop",
             "emergency_stop"
           ]

    assert MissionTabs.snapshot(server: name).last_notice.kind == "emergency_stop"
    assert MissionTabs.snapshot(server: name).emergency.kind == "emergency_stop"
  end

  test "snapshot carries tabs, layout, dance and hops from the one core", %{server: server} do
    open_five(server)
    {:ok, _hop} = MissionTabs.relay("external-1", "internal", "hello", server: server, now_ms: 0)
    snapshot = MissionTabs.snapshot(server: server, now_ms: 0, width: 1600, height: 900)

    assert snapshot.core == MissionTabs.core()
    assert length(snapshot.tabs) == 5
    assert length(snapshot.layout) == 5
    assert length(snapshot.dance.tabs) == 5
    assert length(snapshot.hops) == 1
  end

  test "routing follows the last command or stays pinned to one screen", %{server: server} do
    open_five(server)

    {:ok, _internal} =
      MissionTabs.open_tab("internal", :internal, server: server, bound: true)

    routing = MissionTabs.routing(server: server)
    assert routing.mode == :follow_command
    assert routing.selected_tab == "internal"
    assert routing.delivery_gate == "bound"

    {:ok, routing} = MissionTabs.command_seen("external-3", "overlay", server: server, now_ms: 50)
    assert routing.selected_tab == "external-3"
    assert routing.selected_kind == :external
    assert routing.delivery_gate == "registered_unbound"

    {:ok, routing} = MissionTabs.route(:pinned, "external-2", server: server)
    assert routing.mode == :pinned
    assert routing.selected_tab == "external-2"

    {:ok, routing} = MissionTabs.command_seen("internal", "mission_control", server: server)
    assert routing.selected_tab == "external-2"
    assert routing.last_command_tab == "internal"

    {:ok, routing} = MissionTabs.route(:follow_command, nil, server: server)
    assert routing.selected_tab == "internal"
    assert {:error, :unknown_tab} = MissionTabs.route(:pinned, "ghost", server: server)
    assert MissionTabs.snapshot(server: server).routing.selected_tab == "internal"
  end

  test "corners recognize duplicate and distinct chats before live 2v2", %{server: server} do
    open_five(server)
    corners = MissionTabs.corners(server: server)

    assert Enum.map(corners.screens, &{&1.corner, &1.team, &1.agent}) == [
             {"top_left", "top", "the-corpus"},
             {"top_right", "top", "the-custodian"},
             {"bottom_left", "bottom", "jasom-lam"},
             {"bottom_right", "bottom", "mission-operator"}
           ]

    assert corners.distinct_chats == 0
    assert corners.ready_for_live_2v2 == false

    for slot <- 1..4 do
      assert {:ok, _bound} =
               MissionTabs.bind_chat("external-#{slot}", "main-chat", server: server)
    end

    corners = MissionTabs.corners(server: server)
    assert corners.distinct_chats == 1
    assert corners.duplicate_chat_ids == ["main-chat"]
    assert Enum.all?(corners.screens, &(&1.chat_state == "duplicate"))

    assert {:ok, rehearsal} =
             MissionTabs.team_ping_pong("proof", 1, server: server, now_ms: 4_000)

    assert rehearsal.mode == "rehearsal"
    assert length(rehearsal.hops) == 4

    assert Enum.map(rehearsal.hops, &{&1.from, &1.to, &1.phase}) == [
             {"external-1", "external-3", "serve"},
             {"external-2", "external-4", "serve"},
             {"external-3", "external-2", "return"},
             {"external-4", "external-1", "return"}
           ]

    for slot <- 1..4 do
      assert {:ok, _bound} =
               MissionTabs.bind_chat("external-#{slot}", "chat-#{slot}",
                 server: server,
                 chat_title: "Corner #{slot}"
               )
    end

    corners = MissionTabs.corners(server: server)
    assert corners.distinct_chats == 4
    assert corners.ready_for_live_2v2 == true
    assert Enum.all?(corners.screens, &(&1.chat_state == "distinct"))

    assert {:ok, live} = MissionTabs.team_ping_pong("proof", 2, server: server, now_ms: 8_000)
    assert live.mode == "live"
    assert length(live.hops) == 8
    assert Enum.all?(live.hops, &(&1.chat_from != &1.chat_to))
    assert MissionTabs.snapshot(server: server).match.id == live.id
  end

  test "chair dance removes one seat, holds, and only then takes the next chair", %{
    server: server
  } do
    open_five(server)

    assert {:ok, inventory} =
             MissionTabs.declare_chat_inventory(
               [%{"id" => "main-chat", "title" => "Main", "main" => true}],
               server: server
             )

    assert inventory.main_count == 1
    assert inventory.side_count == 0

    for slot <- 1..4 do
      assert {:ok, _bound} =
               MissionTabs.bind_chat("external-#{slot}", "main-chat", server: server)
    end

    assert {:ok, dance} = MissionTabs.chair_dance_start(server: server)
    assert dance.state == "ready"
    assert dance.queue == ["external-1", "external-2", "external-3", "external-4"]

    assert {:ok, %{step: step, chair_dance: dance}} =
             MissionTabs.chair_dance_step(server: server)

    assert step.corner == "top_left"
    assert step.chat_kind == "main"
    assert step.hold == true
    assert step.verdict =~ "main chat itself is not deletable"
    assert dance.state == "holding"
    assert {:error, :hold_pending} = MissionTabs.chair_dance_step(server: server)

    assert {:ok, %{confirmed: confirmed, chair_dance: dance}} =
             MissionTabs.chair_dance_confirm(
               [%{"id" => "main-chat", "main" => true}],
               server: server
             )

    assert confirmed.confirmed_gone == true
    assert dance.state == "ready"
    assert dance.queue == ["external-2", "external-3", "external-4"]

    for _chair <- 2..4 do
      assert {:ok, _step} = MissionTabs.chair_dance_step(server: server)

      assert {:ok, _confirmed} =
               MissionTabs.chair_dance_confirm(
                 [%{"id" => "main-chat", "main" => true}],
                 server: server
               )
    end

    dance = MissionTabs.chair_dance(server: server)
    assert dance.state == "done"
    assert length(dance.steps) == 4
    corners = MissionTabs.corners(server: server)
    assert corners.distinct_chats == 0
    assert length(corners.unassigned_corners) == 4
    assert MissionTabs.snapshot(server: server).chair_dance.state == "done"
  end

  test "chair dance side chat confirms only when absent from the chat list", %{
    server: server
  } do
    open_five(server)
    assert {:ok, _bound} = MissionTabs.bind_chat("external-1", "side-1", server: server)
    assert {:ok, _dance} = MissionTabs.chair_dance_start(server: server)
    assert {:ok, %{step: step}} = MissionTabs.chair_dance_step(server: server)
    assert step.chat_kind == "side"

    assert {:error, :chat_still_listed} =
             MissionTabs.chair_dance_confirm([%{"id" => "side-1"}], server: server)

    assert {:ok, %{chair_dance: dance}} =
             MissionTabs.chair_dance_confirm([], server: server)

    assert dance.state == "done"
  end
end
