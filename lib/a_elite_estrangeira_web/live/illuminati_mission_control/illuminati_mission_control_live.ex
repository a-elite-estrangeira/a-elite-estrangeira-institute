defmodule AEliteEstrangeiraWeb.IlluminatiMissionControlLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  require Logger

  alias AEliteEstrangeira.EtsRegistry
  alias AEliteEstrangeira.MissionHeartbeat
  alias AEliteEstrangeira.MissionTabs

  @monitor_max_cycles_cap 50
  @monitor_timeout_ms 600_000
  @monitor_max_consecutive_retries 3
  @monitor_modes [
    "Training Mode",
    "Power Training Mode",
    "Farming Mode",
    "Boss Raid Mode",
    "Arena Mode",
    "Guild Mode",
    "Party Mode",
    "Defense Mode",
    "Recovery Mode",
    "Mission Mode"
  ]

  @impl true
  def mount(_params, _session, socket) do
    url = "https://muse.ai"

    socket =
      socket
      |> assign(
        url: url,
        error: nil,
        monitor_next_draft:
          "Continue the cycle of the 42 specializations: 2164 checkpoints of 20 pages remaining. Started with 16 courses crossed against the institute; first application was timeline/window in evidence. Each step: read the next block, cross what the specializations share, apply only what the project lacks and uses today, prove with compile and tests, sync, and report checkpoint, course and pages. Answer with [DRAFT] for the next block and [CONTINUE] until the 2164 close.",
        monitor_marker: "[CONTINUE]",
        monitor_end_message: "2164 checkpoints closed.",
        monitor_max_cycles: 50,
        monitor_cycles: 0,
        monitor_step: 0,
        monitor_armed: false,
        monitor_closed: false,
        monitor_status: "Idle",
        monitor_modes: @monitor_modes,
        monitor_mode: "Mission Mode",
        monitor_mission_id: nil,
        monitor_session_id: nil,
        monitor_response_id: 0,
        monitor_last_response_hash: nil,
        monitor_consecutive_retries: 0,
        monitor_checkpoints: 0,
        analytics: AEliteEstrangeira.Detection.Analytics.mission_summary(0, 0, 0),
        monitor_timeout_ref: nil,
        monitor_timeout_id: 0,
        monitor_last_browser_action: nil,
        monitor_ui_snapshot: nil,
        muse_internal_visible: false,
        mission_tabs: [],
        heartbeat: MissionHeartbeat.status(),
        heartbeat_active: false,
        heartbeat_sent_seq: 0
      )

    socket =
      if connected?(socket) do
        Phoenix.PubSub.subscribe(AEliteEstrangeira.PubSub, "mission-control-backend")
        AEliteEstrangeira.SurfaceBackend.register(:mission_control)
        _external = ensure_tab("external-1", :external, url)
        _internal = ensure_tab("internal", :internal, url)
        socket = assign(socket, mission_tabs: MissionTabs.tabs())

        socket
        |> push_event("open_browser", tab_payload("external-1", url))
        |> maybe_deliver_heartbeat_on_mount()
        |> attach_hook(:backend_snapshot, :after_render, fn socket ->
          AEliteEstrangeira.SurfaceBackend.put_snapshot(
            :mission_control,
            monitor_snapshot(socket.assigns)
          )

          socket
        end)
      else
        socket
      end

    {:ok, socket}
  end

  defp ensure_tab(id, kind, url) do
    case MissionTabs.open_tab(id, kind, url: url, bound: id == "internal") do
      {:ok, tab} ->
        tab

      {:error, :kind_full} ->
        MissionTabs.tabs()
        |> Enum.find(fn tab -> tab.kind == kind end)
    end
  end

  defp monitor_snapshot(assigns) do
    %{
      status: assigns.monitor_status,
      mode: assigns.monitor_mode,
      modes: assigns.monitor_modes,
      draft: assigns.monitor_next_draft,
      marker: assigns.monitor_marker,
      end_message: assigns.monitor_end_message,
      max_cycles: assigns.monitor_max_cycles,
      cycles: assigns.monitor_cycles,
      step: assigns.monitor_step,
      checkpoints: assigns.monitor_checkpoints,
      retries: assigns.monitor_consecutive_retries,
      armed: assigns.monitor_armed,
      closed: assigns.monitor_closed,
      mission_id: assigns.monitor_mission_id,
      last_browser_action: assigns.monitor_last_browser_action,
      ui_snapshot: assigns.monitor_ui_snapshot,
      error: assigns.error,
      analytics: assigns.analytics,
      heartbeat: assigns.heartbeat,
      heartbeat_active: assigns.heartbeat_active,
      tabs: MissionTabs.snapshot()
    }
  end

  @impl true
  def handle_event("load_url", %{"url" => url}, socket) do
    url = normalize_url(url)

    if valid_url?(url) do
      Logger.info("illuminati_mission_control load_url host=#{URI.parse(url).host}")

      {:ok, _tab} = MissionTabs.open_tab("external-1", :external, url: url)

      socket =
        socket
        |> assign(url: url, error: nil, mission_tabs: MissionTabs.tabs())
        |> push_event("open_browser", tab_payload("external-1", url))

      {:noreply, socket}
    else
      Logger.warning(
        "illuminati_mission_control load_url host=#{inspect(URI.parse(url).host)} rejected"
      )

      {:noreply, assign(socket, error: "Invalid URL")}
    end
  end

  def handle_event("reopen_tab", _params, socket) do
    {:ok, _tab} = MissionTabs.open_tab("external-1", :external, url: socket.assigns.url)

    {:noreply,
     socket
     |> assign(mission_tabs: MissionTabs.tabs())
     |> push_event("open_browser", tab_payload("external-1", socket.assigns.url))}
  end

  def handle_event("tab_relay", %{"from" => from, "to" => to, "text" => text}, socket) do
    case MissionTabs.relay(from, to, text) do
      {:ok, hop} ->
        {:noreply,
         socket
         |> assign(
           mission_tabs: MissionTabs.tabs(),
           monitor_status: "Relay #{hop.seq}: #{hop.from} -> #{hop.to}"
         )
         |> push_event("monitor_send", relay_payload(hop))}

      {:error, reason} ->
        {:noreply, assign(socket, monitor_status: "Relay rejected: #{reason}")}
    end
  end

  def handle_event("open_muse_internal", _params, socket) do
    visible = not socket.assigns.muse_internal_visible

    {:ok, _tab} =
      MissionTabs.open_tab("internal", :internal, url: socket.assigns.url, bound: true)

    socket =
      socket
      |> assign(muse_internal_visible: visible, mission_tabs: MissionTabs.tabs())
      |> push_event(
        "open_muse_internal",
        Map.merge(tab_payload("internal", socket.assigns.url), %{visible: visible})
      )

    {:noreply, socket}
  end

  def handle_event("monitor_update", params, socket) do
    socket =
      socket
      |> assign(
        monitor_next_draft:
          Map.get(params, "monitor_next_draft", socket.assigns.monitor_next_draft)
      )
      |> assign(monitor_marker: Map.get(params, "monitor_marker", socket.assigns.monitor_marker))
      |> assign(
        monitor_end_message:
          Map.get(params, "monitor_end_message", socket.assigns.monitor_end_message)
      )
      |> assign(
        monitor_max_cycles:
          parse_max_cycles(
            Map.get(params, "monitor_max_cycles"),
            socket.assigns.monitor_max_cycles
          )
      )
      |> assign(
        monitor_mode: parse_mode(Map.get(params, "monitor_mode"), socket.assigns.monitor_mode)
      )

    {:noreply, socket}
  end

  def handle_event("auto_arm_and_send", _params, socket) do
    draft = String.trim(socket.assigns.monitor_next_draft)
    mode = socket.assigns.monitor_mode

    if draft == "" do
      {:noreply, assign(socket, monitor_status: "Write the next draft first")}
    else
      arm_run(socket, draft, mode)
    end
  end

  def handle_event("monitor_cancel", _params, socket) do
    if socket.assigns.heartbeat_active, do: MissionHeartbeat.stop()

    socket =
      socket
      |> cancel_timeout()
      |> assign(
        monitor_armed: false,
        monitor_closed: true,
        monitor_status: "Stopped, cancelled",
        heartbeat_active: false
      )
      |> refresh_analytics()

    {:noreply, socket}
  end

  def handle_event("monitor_next_question", %{"monitor_next_question" => question}, socket) do
    question = question |> String.split() |> Enum.join(" ") |> String.slice(0, 500)

    cond do
      socket.assigns.monitor_armed ->
        {:noreply, assign(socket, monitor_status: "Stop the current run first")}

      question == "" ->
        {:noreply, assign(socket, monitor_status: "Write the next question first")}

      true ->
        {:noreply,
         assign(socket,
           monitor_next_draft: question,
           monitor_closed: false,
           monitor_status: "Direction set. Arm and send to collect."
         )}
    end
  end

  def handle_event("monitor_response", %{"text" => text}, socket) do
    cmd = control_commands(text)

    if not socket.assigns.monitor_armed do
      socket =
        socket
        |> maybe_set_browser_action(cmd.browser_actions)
        |> maybe_set_ui_snapshot(cmd.ui_snapshot)

      if cmd.arm do
        draft = String.trim(cmd.draft || socket.assigns.monitor_next_draft)
        mode = cmd.mode || socket.assigns.monitor_mode

        if draft == "" do
          {:noreply, assign(socket, monitor_status: "Write the next draft first")}
        else
          socket =
            socket
            |> maybe_set_draft(cmd.draft)
            |> maybe_set_mode(cmd.mode)

          arm_run(socket, draft, mode)
        end
      else
        {:noreply, assign(socket, monitor_status: "Response received, monitor not armed")}
      end
    else
      hash = :erlang.phash2(text)

      if hash == socket.assigns.monitor_last_response_hash do
        {:noreply,
         socket
         |> assign(monitor_status: "Duplicate response ignored")
         |> schedule_timeout()}
      else
        flow = protocol_marker(cmd.flow_text, socket.assigns.monitor_marker)

        socket =
          socket
          |> cancel_timeout()
          |> assign(
            monitor_response_id: socket.assigns.monitor_response_id + 1,
            monitor_last_response_hash: hash
          )
          |> maybe_set_heartbeat_locked_fields(cmd)
          |> maybe_set_browser_action(cmd.browser_actions)
          |> maybe_set_ui_snapshot(cmd.ui_snapshot)

        Logger.info(
          "illuminati_mission_control monitor response mission=#{socket.assigns.monitor_mission_id} response=#{socket.assigns.monitor_response_id}"
        )

        if cmd.cancel do
          if socket.assigns.heartbeat_active, do: MissionHeartbeat.stop()

          socket =
            socket
            |> assign(
              monitor_armed: false,
              monitor_closed: true,
              monitor_status: "Stopped, cancelled",
              heartbeat_active: false
            )
            |> refresh_analytics()

          {:noreply, socket}
        else
          case {flow, socket.assigns.heartbeat_active} do
            {flow, true} when flow in [:continue, :checkpoint] ->
              socket = if flow == :checkpoint, do: record_checkpoint(socket), else: socket

              heartbeat =
                MissionHeartbeat.mark_acknowledged(socket.assigns.heartbeat_sent_seq)

              {:noreply,
               socket
               |> assign(heartbeat: heartbeat)
               |> assign(
                 monitor_status:
                   "Heartbeat message acknowledged by Muse; next piston on the heartbeat",
                 monitor_consecutive_retries: 0
               )
               |> refresh_analytics()
               |> schedule_timeout()}

            {:retry, true} ->
              retries = socket.assigns.monitor_consecutive_retries + 1

              if retries >= @monitor_max_consecutive_retries do
                MissionHeartbeat.stop()
                stop(socket, "Stopped, exhausted")
              else
                {:noreply,
                 socket
                 |> assign(
                   monitor_consecutive_retries: retries,
                   monitor_status: "Heartbeat message retrying to Muse"
                 )
                 |> refresh_analytics()
                 |> schedule_timeout()
                 |> push_event("monitor_send", %{text: socket.assigns.heartbeat.message})}
              end

            {:complete, true} ->
              MissionHeartbeat.stop()

              socket =
                socket
                |> assign(
                  monitor_armed: false,
                  monitor_closed: true,
                  monitor_status: "Completed, sending end message",
                  heartbeat_active: false
                )
                |> refresh_analytics()
                |> push_event("monitor_send", %{text: socket.assigns.monitor_end_message})

              {:noreply, socket}

            {:block, _} ->
              stop(socket, "Stopped, blocked")

            {:failed, _} ->
              stop(socket, "Stopped, failed")

            {:exhausted, _} ->
              stop(socket, "Stopped, exhausted")

            {:approval_required, _} ->
              stop(socket, "Stopped, approval required")

            {:switch_agent, _} ->
              stop(socket, "Stopped, switch agent requested")

            {:switch_class, _} ->
              stop(socket, "Stopped, switch class requested")

            {:verify, _} ->
              stop(socket, "Stopped, verification requested")

            {:complete, _} ->
              socket =
                socket
                |> assign(
                  monitor_armed: false,
                  monitor_closed: true,
                  monitor_status: "Completed, sending end message"
                )
                |> refresh_analytics()
                |> push_event("monitor_send", %{text: socket.assigns.monitor_end_message})

              {:noreply, socket}

            {:retry, _} ->
              retries = socket.assigns.monitor_consecutive_retries + 1

              if retries >= @monitor_max_consecutive_retries do
                stop(socket, "Stopped, exhausted")
              else
                socket = assign(socket, monitor_consecutive_retries: retries)
                retry_step(socket, cmd.ui_snapshot)
              end

            {:checkpoint, _} ->
              socket = record_checkpoint(socket)
              advance_step(socket, cmd.ui_snapshot)

            {:continue, _} ->
              advance_step(socket, cmd.ui_snapshot)

            {:none, _} ->
              {:noreply,
               socket
               |> assign(monitor_status: "Response received, waiting for the marker")
               |> schedule_timeout()}
          end
        end
      end
    end
  end

  @impl true
  def handle_info({:mission_backend_action, "configure", params}, socket) do
    handle_event("monitor_update", params, socket)
  end

  def handle_info({:mission_backend_action, "arm", _params}, socket) do
    handle_event("auto_arm_and_send", %{}, socket)
  end

  def handle_info({:mission_backend_action, "stop", _params}, socket) do
    handle_event("monitor_cancel", %{}, socket)
  end

  def handle_info({:mission_backend_action, "next_question", params}, socket) do
    handle_event(
      "monitor_next_question",
      %{"monitor_next_question" => params["question"] || params["monitor_next_question"] || ""},
      socket
    )
  end

  def handle_info({:mission_backend_action, "open_tab", params}, socket) do
    socket = assign(socket, mission_tabs: MissionTabs.tabs())

    if params["kind"] == "external" and is_binary(params["tab"]) do
      url = params["url"] || socket.assigns.url
      {:noreply, push_event(socket, "open_browser", tab_payload(params["tab"], url))}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:mission_backend_action, "close_tab", params}, socket) do
    socket = assign(socket, mission_tabs: MissionTabs.tabs())

    if is_binary(params["tab"]) do
      {:noreply, push_event(socket, "close_tab", tab_payload(params["tab"], socket.assigns.url))}
    else
      {:noreply, socket}
    end
  end

  def handle_info({:mission_tab_relay, hop}, socket) do
    {:noreply,
     socket
     |> assign(
       mission_tabs: MissionTabs.tabs(),
       monitor_status: "Relay #{hop.seq}: #{hop.from} -> #{hop.to}"
     )
     |> push_event("monitor_send", relay_payload(hop))}
  end

  def handle_info({:mission_heartbeat, heartbeat, event}, socket) do
    socket =
      socket
      |> assign(heartbeat: heartbeat)
      |> put_flash(:info, "Mission heartbeat #{event}: cycle #{heartbeat[:cycles]}")

    socket =
      case event do
        event when event in [:start, :advance, :file_swap] ->
          deliver_heartbeat(socket, heartbeat)

        event when event in [:pre_pause, :pre_stop] ->
          socket
          |> assign(monitor_status: "Warning sent and recorded before the machine changes state")
          |> push_event("monitor_send", %{text: heartbeat.message})

        :stop ->
          socket
          |> cancel_timeout()
          |> assign(
            monitor_armed: false,
            monitor_closed: true,
            heartbeat_active: false,
            monitor_status: "Heartbeat stopped; green start resumes from the same cycle"
          )
          |> push_event("monitor_send", %{text: heartbeat.message})

        :cycles_reset ->
          socket
          |> cancel_timeout()
          |> assign(
            monitor_armed: false,
            monitor_closed: true,
            heartbeat_active: false,
            heartbeat_sent_seq: 0,
            monitor_status: "Cycles reset to zero; green start arms a fresh run"
          )

        :pause ->
          socket
          |> cancel_timeout()
          |> assign(
            monitor_armed: false,
            monitor_closed: true,
            heartbeat_active: false,
            monitor_status: "Heartbeat paused; green continue resumes from the same cycle"
          )
          |> push_event("monitor_send", %{text: heartbeat.message})

        :emergency_stop ->
          socket
          |> cancel_timeout()
          |> assign(
            monitor_armed: false,
            monitor_closed: true,
            heartbeat_active: false,
            monitor_status: "EMERGENCY STOP latched; reset is deliberate and separate from start"
          )
          |> push_event("monitor_send", %{text: heartbeat.message})

        :emergency_reset_request ->
          socket
          |> assign(
            heartbeat_active: false,
            monitor_status: "SURE? Reset requested and recorded; stop still latched"
          )
          |> push_event("monitor_send", %{text: heartbeat.message})

        :emergency_reset ->
          socket
          |> assign(
            heartbeat_active: false,
            monitor_status: "Emergency reset; machine stays stopped until the owner starts it"
          )
          |> push_event("monitor_send", %{text: heartbeat.message})

        _ ->
          socket
      end

    {:noreply, socket}
  end

  def handle_info({:mission_notice, notice, tab_notice}, socket) do
    {:noreply,
     assign(socket,
       mission_tabs: MissionTabs.tabs(),
       monitor_status:
         "#{notice.kind} recorded for #{tab_notice.external_recipients} external and " <>
           "#{tab_notice.internal_recipients} internal tab(s) on one core"
     )}
  end

  def handle_info({:emergency_stop, notice}, socket) do
    socket =
      socket
      |> cancel_timeout()
      |> assign(
        mission_tabs: MissionTabs.tabs(),
        monitor_armed: false,
        monitor_closed: true,
        heartbeat_active: false,
        monitor_status:
          "EMERGENCY STOP sent to #{notice.external_recipients} external and #{notice.internal_recipients} internal tab(s) on one core"
      )

    {:noreply, socket}
  end

  def handle_info({:monitor_timeout, id}, socket) do
    if socket.assigns.monitor_armed and id == socket.assigns.monitor_timeout_id do
      {:noreply,
       assign(socket,
         monitor_armed: false,
         monitor_closed: true,
         monitor_timeout_ref: nil,
         monitor_status: "Stopped, timeout"
       )
       |> refresh_analytics()}
    else
      {:noreply, socket}
    end
  end

  defp maybe_set_heartbeat_locked_fields(%{assigns: %{heartbeat_active: true}} = socket, _cmd),
    do: socket

  defp maybe_set_heartbeat_locked_fields(socket, cmd) do
    socket
    |> maybe_set_draft(cmd.draft)
    |> maybe_set_mode(cmd.mode)
    |> maybe_set_marker(cmd.marker)
    |> maybe_set_max_cycles(cmd.max_cycles)
    |> maybe_set_end_message(cmd.end_message)
  end

  defp maybe_deliver_heartbeat_on_mount(socket) do
    heartbeat = socket.assigns.heartbeat

    if heartbeat.running do
      deliver_heartbeat(socket, heartbeat)
    else
      socket
    end
  end

  defp deliver_heartbeat(socket, heartbeat) do
    seq = heartbeat.message_seq

    cond do
      not is_binary(heartbeat.message) or seq == 0 ->
        socket

      seq <= socket.assigns.heartbeat_sent_seq ->
        socket

      seq <= heartbeat.delivery.delivered_seq ->
        assign(socket, heartbeat_sent_seq: seq)

      socket.assigns.heartbeat_active and socket.assigns.monitor_armed ->
        socket
        |> assign(
          heartbeat_sent_seq: seq,
          monitor_step: max(heartbeat.cycles, 1),
          monitor_cycles: heartbeat.cycles,
          monitor_next_draft: heartbeat.message,
          monitor_status:
            "Heartbeat ring #{heartbeat.ring} piston #{heartbeat.piston} sent to Muse"
        )
        |> schedule_timeout()
        |> push_event("monitor_send", %{text: heartbeat.message})
        |> mark_heartbeat_delivered(seq)

      true ->
        socket
        |> assign(
          heartbeat_active: true,
          heartbeat_sent_seq: seq,
          monitor_next_draft: heartbeat.message,
          monitor_end_message: "Mission heartbeat stopped.",
          monitor_marker: "[CONTINUE]",
          monitor_mode: "Mission Mode"
        )
        |> arm_heartbeat(heartbeat)
    end
  end

  defp arm_heartbeat(socket, heartbeat) do
    {:noreply, socket} = arm_run(socket, heartbeat.message, "Mission Mode")

    socket
    |> assign(
      monitor_step: max(heartbeat.cycles, 1),
      monitor_cycles: heartbeat.cycles,
      monitor_status: "Heartbeat armed and sent to Muse"
    )
    |> mark_heartbeat_delivered(heartbeat.message_seq)
  end

  defp mark_heartbeat_delivered(socket, seq) do
    heartbeat = MissionHeartbeat.mark_delivered(seq)
    assign(socket, heartbeat: heartbeat)
  end

  defp tab_payload(tab, url) do
    %{url: url, tab: tab, core: MissionTabs.core(), session: MissionTabs.session()}
  end

  defp relay_payload(hop) do
    %{
      text: hop.text,
      tab: hop.to,
      from: hop.from,
      seq: hop.seq,
      core: hop.core,
      session: hop.session
    }
  end

  defp arm_run(socket, draft, mode) do
    socket =
      socket
      |> assign(
        monitor_armed: true,
        monitor_closed: false,
        monitor_cycles: 0,
        monitor_step: 1,
        monitor_mission_id: new_id("mission"),
        monitor_session_id: new_id("session"),
        monitor_response_id: 0,
        monitor_last_response_hash: nil,
        monitor_consecutive_retries: 0,
        monitor_checkpoints: 0,
        analytics: AEliteEstrangeira.Detection.Analytics.mission_summary(0, 0, 0),
        monitor_ui_snapshot: nil,
        monitor_status: "Armed, sending Step 1"
      )
      |> schedule_timeout()
      |> push_event("monitor_send", %{text: step_text(1, mode, draft, nil)})

    Logger.info(
      "illuminati_mission_control monitor armed mission=#{socket.assigns.monitor_mission_id} session=#{socket.assigns.monitor_session_id} mode=#{mode}"
    )

    {:noreply, socket}
  end

  defp control_commands(text) do
    draft =
      case Regex.run(~r/\[DRAFT\](.*?)\[\/DRAFT\]/is, text, capture: :all_but_first) do
        [d] -> String.trim(d)
        _ -> nil
      end

    mode =
      case Regex.run(~r/\[MODE:\s*([^\]]+)\]/i, text, capture: :all_but_first) do
        [m] ->
          m = String.trim(m)
          Enum.find(@monitor_modes, fn x -> String.downcase(x) == String.downcase(m) end)

        _ ->
          nil
      end

    marker =
      case Regex.run(~r/\[MARKER:\s*([^\]]+)\]/i, text, capture: :all_but_first) do
        [m] -> String.trim(m)
        _ -> nil
      end

    max_cycles =
      case Regex.run(~r/\[MAX_CYCLES:\s*([^\]]+)\]/i, text, capture: :all_but_first) do
        [n] ->
          case Integer.parse(String.trim(n)) do
            {v, _} -> v |> min(@monitor_max_cycles_cap) |> max(1)
            :error -> nil
          end

        _ ->
          nil
      end

    end_message =
      case Regex.run(~r/\[END_MESSAGE:\s*([^\]]+)\]/i, text, capture: :all_but_first) do
        [m] -> String.trim(m)
        _ -> nil
      end

    browser_actions =
      Regex.scan(~r/\[BROWSER-ACTION\s+([^\]]+)\]/i, text, capture: :all_but_first)
      |> List.flatten()
      |> Enum.map(&String.trim/1)
      |> Enum.reject(&(&1 == ""))

    ui_snapshot =
      case Regex.run(~r/\[UI-SNAPSHOT\](.*?)\[\/UI-SNAPSHOT\]/is, text, capture: :all_but_first) do
        [s] ->
          s = String.trim(s)
          if s == "", do: nil, else: s

        _ ->
          nil
      end

    arm = Regex.match?(~r/\[ARM\]/i, text)
    cancel = Regex.match?(~r/\[CANCEL\]/i, text)

    flow_text =
      text
      |> String.replace(~r/\[DRAFT\].*?\[\/DRAFT\]/is, "")
      |> String.replace(~r/\[MODE:\s*[^\]]+\]/i, "")
      |> String.replace(~r/\[MARKER:\s*[^\]]+\]/i, "")
      |> String.replace(~r/\[MAX_CYCLES:\s*[^\]]+\]/i, "")
      |> String.replace(~r/\[END_MESSAGE:\s*[^\]]+\]/i, "")
      |> String.replace(~r/\[BROWSER-ACTION\s+[^\]]+\]/i, "")
      |> String.replace(~r/\[UI-SNAPSHOT\].*?\[\/UI-SNAPSHOT\]/is, "")
      |> String.replace(~r/\[ARM\]/i, "")
      |> String.replace(~r/\[CANCEL\]/i, "")

    %{
      draft: draft,
      mode: mode,
      marker: marker,
      max_cycles: max_cycles,
      end_message: end_message,
      browser_actions: browser_actions,
      ui_snapshot: ui_snapshot,
      arm: arm,
      cancel: cancel,
      flow_text: flow_text
    }
  end

  defp maybe_set_draft(socket, nil), do: socket
  defp maybe_set_draft(socket, ""), do: socket
  defp maybe_set_draft(socket, draft), do: assign(socket, monitor_next_draft: draft)

  defp maybe_set_mode(socket, nil), do: socket
  defp maybe_set_mode(socket, mode), do: assign(socket, monitor_mode: mode)

  defp maybe_set_marker(socket, nil), do: socket
  defp maybe_set_marker(socket, ""), do: socket
  defp maybe_set_marker(socket, marker), do: assign(socket, monitor_marker: marker)

  defp maybe_set_max_cycles(socket, nil), do: socket
  defp maybe_set_max_cycles(socket, n), do: assign(socket, monitor_max_cycles: n)

  defp maybe_set_end_message(socket, nil), do: socket
  defp maybe_set_end_message(socket, ""), do: socket
  defp maybe_set_end_message(socket, msg), do: assign(socket, monitor_end_message: msg)

  defp maybe_set_browser_action(socket, []), do: socket

  defp maybe_set_browser_action(socket, actions),
    do: assign(socket, monitor_last_browser_action: Enum.join(actions, "; "))

  defp maybe_set_ui_snapshot(socket, nil), do: socket
  defp maybe_set_ui_snapshot(socket, ""), do: socket
  defp maybe_set_ui_snapshot(socket, snap), do: assign(socket, monitor_ui_snapshot: snap)

  defp protocol_marker(text, marker) do
    cond do
      has_exact_token?(text, "[BLOCK]") -> :block
      has_exact_token?(text, "[FAILED]") -> :failed
      has_exact_token?(text, "[EXHAUSTED]") -> :exhausted
      has_exact_token?(text, "[APPROVAL_REQUIRED]") -> :approval_required
      has_exact_token?(text, "[SWITCH_AGENT]") -> :switch_agent
      has_exact_token?(text, "[SWITCH_CLASS]") -> :switch_class
      has_exact_token?(text, "[VERIFY]") -> :verify
      has_exact_token?(text, "[COMPLETE]") -> :complete
      has_exact_token?(text, "[RETRY]") -> :retry
      has_exact_token?(text, "[CHECKPOINT]") -> :checkpoint
      has_exact_token?(text, marker) -> :continue
      true -> :none
    end
  end

  defp has_exact_token?(text, token) do
    token = String.trim(token)

    if token == "" do
      false
    else
      pattern = "(?<![A-Za-z0-9])" <> Regex.escape(token) <> "(?![A-Za-z0-9])"
      Regex.match?(Regex.compile!(pattern, "i"), text)
    end
  end

  defp stop(socket, status) do
    if socket.assigns.heartbeat_active, do: MissionHeartbeat.stop()

    socket =
      socket
      |> assign(
        monitor_armed: false,
        monitor_closed: true,
        monitor_status: status,
        heartbeat_active: false
      )
      |> refresh_analytics()

    {:noreply, socket}
  end

  defp refresh_analytics(socket) do
    assign(socket,
      analytics:
        AEliteEstrangeira.Detection.Analytics.mission_summary(
          socket.assigns.monitor_checkpoints,
          socket.assigns.monitor_cycles,
          socket.assigns.monitor_consecutive_retries
        )
    )
  end

  defp advance_step(socket, snapshot) do
    cycles = socket.assigns.monitor_cycles + 1

    if cycles >= socket.assigns.monitor_max_cycles do
      finish_at_max(socket, cycles)
    else
      step = socket.assigns.monitor_step + 1
      mode = socket.assigns.monitor_mode
      draft = socket.assigns.monitor_next_draft

      socket =
        socket
        |> assign(
          monitor_cycles: cycles,
          monitor_step: step,
          monitor_consecutive_retries: 0,
          monitor_status: "Step #{step - 1} received, sending Step #{step}"
        )
        |> refresh_analytics()
        |> schedule_timeout()
        |> push_event("monitor_send", %{text: step_text(step, mode, draft, snapshot)})

      {:noreply, socket}
    end
  end

  defp retry_step(socket, snapshot) do
    cycles = socket.assigns.monitor_cycles + 1

    if cycles >= socket.assigns.monitor_max_cycles do
      finish_at_max(socket, cycles)
    else
      step = socket.assigns.monitor_step
      mode = socket.assigns.monitor_mode
      draft = socket.assigns.monitor_next_draft

      socket =
        socket
        |> assign(
          monitor_cycles: cycles,
          monitor_status: "Step #{step} received, retrying Step #{step}"
        )
        |> refresh_analytics()
        |> schedule_timeout()
        |> push_event("monitor_send", %{text: step_text(step, mode, draft, snapshot)})

      {:noreply, socket}
    end
  end

  defp finish_at_max(socket, cycles) do
    socket =
      socket
      |> assign(
        monitor_cycles: cycles,
        monitor_armed: false,
        monitor_closed: true,
        monitor_status: "Max cycles reached, sending end message"
      )
      |> refresh_analytics()
      |> push_event("monitor_send", %{text: socket.assigns.monitor_end_message})

    {:noreply, socket}
  end

  defp record_checkpoint(socket) do
    _ =
      EtsRegistry.mark_seen(
        EtsRegistry,
        "mission:checkpoint:#{socket.assigns.monitor_mission_id}:#{socket.assigns.monitor_step}"
      )

    _ = EtsRegistry.incr(EtsRegistry, "mission:checkpoints")

    Logger.info(
      "illuminati_mission_control monitor checkpoint step=#{socket.assigns.monitor_step} mission=#{socket.assigns.monitor_mission_id}"
    )

    assign(socket, monitor_checkpoints: socket.assigns.monitor_checkpoints + 1)
  end

  defp step_text(step, mode, draft, nil), do: "Step #{step} [#{mode}]: " <> String.trim(draft)
  defp step_text(step, mode, draft, ""), do: "Step #{step} [#{mode}]: " <> String.trim(draft)

  defp step_text(step, mode, draft, snapshot) do
    "[UI]\n" <> snapshot <> "\n[/UI]\nStep #{step} [#{mode}]: " <> String.trim(draft)
  end

  defp new_id(prefix) do
    prefix <> "-" <> Base.encode16(:crypto.strong_rand_bytes(8), case: :lower)
  end

  defp schedule_timeout(socket) do
    socket = cancel_timeout(socket)
    id = socket.assigns.monitor_timeout_id + 1
    ref = Process.send_after(self(), {:monitor_timeout, id}, @monitor_timeout_ms)
    assign(socket, monitor_timeout_ref: ref, monitor_timeout_id: id)
  end

  defp cancel_timeout(socket) do
    case socket.assigns.monitor_timeout_ref do
      nil ->
        socket

      ref ->
        Process.cancel_timer(ref)
        assign(socket, monitor_timeout_ref: nil)
    end
  end

  defp parse_mode(nil, current), do: current

  defp parse_mode(value, current) do
    if value in @monitor_modes, do: value, else: current
  end

  defp parse_max_cycles(nil, current), do: current

  defp parse_max_cycles(value, current) do
    case Integer.parse(String.trim(value)) do
      {n, _} when n >= 1 -> min(n, @monitor_max_cycles_cap)
      _ -> current
    end
  end

  defp normalize_url(url) do
    url = String.trim(url)

    cond do
      url == "" ->
        "https://muse.ai"

      String.starts_with?(url, "http://") or String.starts_with?(url, "https://") ->
        url

      true ->
        "https://" <> url
    end
  end

  defp valid_url?(url) do
    case URI.parse(url) do
      %URI{scheme: "https", host: host, userinfo: nil} when host in ["muse.ai", "www.muse.ai"] ->
        true

      _ ->
        false
    end
  end
end
