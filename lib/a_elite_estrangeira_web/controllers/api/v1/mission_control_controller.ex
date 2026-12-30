defmodule AEliteEstrangeiraWeb.Api.V1.MissionControlController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.MissionHeartbeat
  alias AEliteEstrangeira.MissionTabs
  alias AEliteEstrangeira.SurfaceBackend

  @surface_actions ["configure", "arm", "stop", "next_question"]
  @tab_actions [
    "open_tab",
    "close_tab",
    "relay",
    "ping_pong",
    "team_ping_pong",
    "bind_chat",
    "route_tab",
    "command_seen",
    "split_tabs",
    "chat_inventory",
    "chair_dance_start",
    "chair_dance_step",
    "chair_dance_confirm"
  ]
  @heartbeat_actions [
    "emergency_stop",
    "emergency_reset_request",
    "emergency_reset",
    "heartbeat_start",
    "heartbeat_pause",
    "heartbeat_reset_cycles",
    "heartbeat_stop",
    "heartbeat_tick",
    "heartbeat_announce_swap",
    "heartbeat_self_stop",
    "heartbeat_swap_event",
    "heartbeat_play_game",
    "heartbeat_next_game",
    "heartbeat_remove_battery",
    "heartbeat_restore_battery",
    "heartbeat_create_game",
    "heartbeat_fuse_batteries",
    "heartbeat_fusion_speedup",
    "heartbeat_collect_fusion",
    "heartbeat_auto_rotate",
    "heartbeat_run_ring",
    "heartbeat_run_to_ring"
  ]
  @actions @surface_actions ++ @tab_actions ++ @heartbeat_actions

  def index(conn, params) do
    json(conn, overview(params))
  end

  def run_action(conn, %{"action" => action} = params) when action in @tab_actions do
    case tab_action(action, params) do
      {:ok, result} ->
        delivery = deliver(action, params, result)

        conn
        |> put_status(202)
        |> json(%{
          action: action,
          state: "accepted",
          delivery: delivery,
          result: result,
          overview: overview(params)
        })

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{action: action, error: to_string(reason), overview: overview(params)})
    end
  end

  def run_action(conn, %{"action" => action} = params)
      when action in @heartbeat_actions do
    before_seq = MissionHeartbeat.status().message_seq

    heartbeat =
      case action do
        "emergency_stop" ->
          MissionHeartbeat.emergency_stop(source(params))

        "emergency_reset_request" ->
          MissionHeartbeat.emergency_reset_request(source(params))

        "emergency_reset" ->
          MissionHeartbeat.emergency_reset(source(params))

        "heartbeat_start" ->
          MissionHeartbeat.start()

        "heartbeat_pause" ->
          MissionHeartbeat.pause()

        "heartbeat_reset_cycles" ->
          MissionHeartbeat.reset_cycles(source(params))

        "heartbeat_stop" ->
          MissionHeartbeat.stop()

        "heartbeat_tick" ->
          MissionHeartbeat.tick()

        "heartbeat_announce_swap" ->
          MissionHeartbeat.announce_swap(
            to_string(params["file"] || ""),
            to_string(params["hash_before"] || ""),
            to_string(params["hash_after"] || "")
          )

        "heartbeat_self_stop" ->
          MissionHeartbeat.self_stop(source(params))

        "heartbeat_swap_event" ->
          MissionHeartbeat.swap_event(
            to_string(params["from_event"] || ""),
            to_string(params["to_event"] || "")
          )

        "heartbeat_play_game" ->
          MissionHeartbeat.play_game(to_string(params["game"] || params["name"] || ""))

        "heartbeat_next_game" ->
          MissionHeartbeat.next_game(source(params))

        "heartbeat_remove_battery" ->
          MissionHeartbeat.remove_battery(to_string(params["name"] || params["game"] || ""))

        "heartbeat_restore_battery" ->
          MissionHeartbeat.restore_battery(to_string(params["name"] || params["game"] || ""))

        "heartbeat_create_game" ->
          MissionHeartbeat.create_game(
            to_string(params["name"] || ""),
            if(is_binary(params["objective"]), do: params["objective"])
          )

        "heartbeat_fuse_batteries" ->
          MissionHeartbeat.fuse_batteries(
            to_string(params["first"] || ""),
            to_string(params["second"] || ""),
            powerup_level(params)
          )

        "heartbeat_fusion_speedup" ->
          MissionHeartbeat.fusion_speedup(to_string(params["name"] || params["game"] || ""))

        "heartbeat_collect_fusion" ->
          MissionHeartbeat.collect_fusion(to_string(params["name"] || params["game"] || ""))

        "heartbeat_auto_rotate" ->
          MissionHeartbeat.set_auto_rotate(params["enabled"] == true)

        "heartbeat_run_ring" ->
          MissionHeartbeat.run_ring()

        "heartbeat_run_to_ring" ->
          MissionHeartbeat.run_to_ring(target_ring(params))
      end

    notices =
      heartbeat.notices
      |> Enum.filter(&(&1.seq > before_seq))
      |> Enum.map(fn notice ->
        {:ok, tab_notice} = MissionTabs.broadcast_notice(notice.kind, notice.message)

        Phoenix.PubSub.broadcast(
          AEliteEstrangeira.PubSub,
          "mission-control-backend",
          {:mission_notice, notice, tab_notice}
        )

        if notice.kind == "emergency_stop" do
          Phoenix.PubSub.broadcast(
            AEliteEstrangeira.PubSub,
            "mission-control-backend",
            {:emergency_stop, tab_notice}
          )
        end

        tab_notice
      end)

    emergency = List.last(notices)

    conn
    |> put_status(202)
    |> json(%{
      action: action,
      state: "accepted",
      heartbeat: heartbeat,
      emergency: emergency,
      notices: notices,
      overview: overview(params)
    })
  end

  def run_action(conn, %{"action" => action} = params) when action in @surface_actions do
    if SurfaceBackend.surface_open?(:mission_control) do
      Phoenix.PubSub.broadcast(
        AEliteEstrangeira.PubSub,
        "mission-control-backend",
        {:mission_backend_action, action, params}
      )

      conn
      |> put_status(202)
      |> json(%{action: action, state: "accepted", overview: overview(params)})
    else
      conn
      |> put_status(409)
      |> json(%{action: action, state: "surface_not_open", overview: overview(params)})
    end
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: @actions})
  end

  defp maybe_put(opts, _key, nil), do: opts
  defp maybe_put(opts, key, value), do: Keyword.put(opts, key, value)

  defp tab_action("open_tab", params) do
    with {:ok, kind} <- parse_kind(params["kind"]),
         id when is_binary(id) <- params["tab"] do
      MissionTabs.open_tab(id, kind,
        url: params["url"],
        bound: params["bound"] == true,
        chat_id: params["chat_id"],
        chat_title: params["chat_title"],
        agent: params["agent"],
        core: params["core"] || MissionTabs.core(),
        session: params["session"] || MissionTabs.session()
      )
    else
      _ -> {:error, :invalid_tab}
    end
  end

  defp tab_action("close_tab", params) do
    case params["tab"] do
      id when is_binary(id) ->
        case MissionTabs.close_tab(id) do
          :ok -> {:ok, %{tab: id, closed: true}}
          {:error, reason} -> {:error, reason}
        end

      _ ->
        {:error, :invalid_tab}
    end
  end

  defp tab_action("route_tab", params) do
    case params["mode"] do
      "follow_command" ->
        MissionTabs.route(:follow_command)

      "pinned" ->
        if is_binary(params["tab"]),
          do: MissionTabs.route(:pinned, params["tab"]),
          else: {:error, :invalid_route}

      _ ->
        {:error, :invalid_route}
    end
  end

  defp tab_action("split_tabs", params) do
    chats = if is_map(params["chats"]), do: params["chats"], else: %{}

    tabs =
      for slot <- 1..MissionTabs.max_external() do
        chat = chats[to_string(slot)] || chats["external-#{slot}"] || %{}

        opts =
          [url: chat["url"] || MissionTabs.boot_url(), bound: true]
          |> maybe_put(:chat_id, chat["chat_id"])
          |> maybe_put(:chat_title, chat["chat_title"])
          |> maybe_put(:agent, chat["agent"])

        {:ok, tab} = MissionTabs.open_tab("external-#{slot}", :external, opts)
        tab
      end

    snapshot = MissionTabs.snapshot()
    {:ok, %{split: length(tabs), tabs: tabs, layout: snapshot.layout, corners: snapshot.corners}}
  end

  defp tab_action("command_seen", params) do
    with tab when is_binary(tab) <- params["tab"],
         source when is_binary(source) <- params["source"] do
      MissionTabs.command_seen(tab, source)
    else
      _ -> {:error, :invalid_command}
    end
  end

  defp tab_action("relay", params) do
    with from when is_binary(from) <- params["from"],
         to when is_binary(to) <- params["to"],
         text when is_binary(text) <- params["text"] do
      MissionTabs.relay(from, to, text)
    else
      _ -> {:error, :invalid_relay}
    end
  end

  defp tab_action("ping_pong", params) do
    with first when is_binary(first) <- params["from"],
         second when is_binary(second) <- params["to"],
         text when is_binary(text) <- params["text"],
         {rounds, ""} <- Integer.parse(to_string(params["rounds"] || 1)) do
      case MissionTabs.ping_pong(first, second, text, rounds) do
        {:ok, hops} -> {:ok, %{hops: hops}}
        {:error, reason} -> {:error, reason}
      end
    else
      _ -> {:error, :invalid_ping_pong}
    end
  end

  defp tab_action("bind_chat", params) do
    with tab when is_binary(tab) <- params["tab"],
         chat_id when is_binary(chat_id) <- params["chat_id"] do
      MissionTabs.bind_chat(tab, chat_id,
        chat_title: params["chat_title"],
        url: params["url"],
        bound: params["bound"] != false
      )
    else
      _ -> {:error, :invalid_chat_binding}
    end
  end

  defp tab_action("team_ping_pong", params) do
    with text when is_binary(text) <- params["text"],
         {rounds, ""} <- Integer.parse(to_string(params["rounds"] || 1)) do
      MissionTabs.team_ping_pong(text, rounds)
    else
      _ -> {:error, :invalid_team_ping_pong}
    end
  end

  defp tab_action("chat_inventory", params) do
    MissionTabs.declare_chat_inventory(chat_list(params))
  end

  defp tab_action("chair_dance_start", _params), do: MissionTabs.chair_dance_start()

  defp tab_action("chair_dance_step", _params), do: MissionTabs.chair_dance_step()

  defp tab_action("chair_dance_confirm", params) do
    MissionTabs.chair_dance_confirm(chat_list(params))
  end

  defp chat_list(params) do
    if is_list(params["chats"]), do: params["chats"], else: []
  end

  defp deliver(action, params, _result)
       when action in [
              "open_tab",
              "close_tab",
              "route_tab",
              "command_seen",
              "split_tabs",
              "bind_chat",
              "chat_inventory",
              "chair_dance_start",
              "chair_dance_step",
              "chair_dance_confirm"
            ] do
    broadcast_tab_action(action, params)
  end

  defp deliver("relay", _params, hop) do
    Phoenix.PubSub.broadcast(
      AEliteEstrangeira.PubSub,
      "mission-control-backend",
      {:mission_tab_relay, hop}
    )

    if SurfaceBackend.surface_open?(:mission_control),
      do: "pushed_to_surface",
      else: "recorded_only"
  end

  defp deliver("team_ping_pong", _params, %{hops: hops}) do
    Enum.each(hops, fn hop ->
      Phoenix.PubSub.broadcast(
        AEliteEstrangeira.PubSub,
        "mission-control-backend",
        {:mission_tab_relay, hop}
      )
    end)

    if SurfaceBackend.surface_open?(:mission_control),
      do: "pushed_to_surface",
      else: "recorded_only"
  end

  defp deliver("ping_pong", _params, %{hops: hops}) do
    Enum.each(hops, fn hop ->
      Phoenix.PubSub.broadcast(
        AEliteEstrangeira.PubSub,
        "mission-control-backend",
        {:mission_tab_relay, hop}
      )
    end)

    if SurfaceBackend.surface_open?(:mission_control),
      do: "pushed_to_surface",
      else: "recorded_only"
  end

  defp broadcast_tab_action(action, params) do
    Phoenix.PubSub.broadcast(
      AEliteEstrangeira.PubSub,
      "mission-control-backend",
      {:mission_backend_action, action, params}
    )

    if SurfaceBackend.surface_open?(:mission_control),
      do: "pushed_to_surface",
      else: "recorded_only"
  end

  defp parse_kind("external"), do: {:ok, :external}
  defp parse_kind("internal"), do: {:ok, :internal}
  defp parse_kind(_kind), do: :error

  defp overview(params) do
    %{
      surface_open: SurfaceBackend.surface_open?(:mission_control),
      monitor: SurfaceBackend.snapshot(:mission_control),
      tabs:
        MissionTabs.snapshot(
          width: parse_dimension(params["width"], 1920),
          height: parse_dimension(params["height"], 1080)
        ),
      heartbeat: MissionHeartbeat.status(),
      actions: @actions
    }
  end

  defp source(params) do
    case params["source"] do
      source when source in ["ask_ai", "mission_control", "api", "owner"] -> source
      _ -> "owner"
    end
  end

  defp parse_dimension(value, default) do
    case Integer.parse(to_string(value || "")) do
      {dimension, ""} when dimension > 0 -> dimension
      _ -> default
    end
  end

  defp powerup_level(params) do
    case params["powerup_level"] do
      value when is_integer(value) -> value
      value when is_binary(value) -> Integer.parse(value) |> elem(0)
      _ -> 0
    end
  rescue
    _ -> 0
  end

  defp target_ring(params) do
    case Integer.parse(to_string(params["target_ring"] || "3")) do
      {target, ""} when target > 0 -> target
      _ -> 3
    end
  end
end
