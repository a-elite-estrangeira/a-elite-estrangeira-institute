defmodule AEliteEstrangeiraWeb.IlluminatiCareerControlLive do
  use AEliteEstrangeiraWeb, :live_view

  alias AEliteEstrangeira.BrowserProfileImport
  alias AEliteEstrangeira.CareerSession

  @known "Brave Personal profile data imports into Career Control; the signed-in session opens in the original Personal profile"
  @default_to_discover "Which roles, people or signals need action today?"

  def mount(params, _session, socket) do
    {to_discover, check} = direction(params["objective"])
    profiles = BrowserProfileImport.detect()
    personal = Enum.find(profiles, &(&1.name == BrowserProfileImport.profile_name()))
    import_status = BrowserProfileImport.import_status()

    socket =
      assign(socket,
        direction_known: @known,
        direction_to_discover: to_discover,
        direction_check: check,
        session_state: :unknown,
        session_label: CareerSession.label(:unknown),
        session_action: session_action(:unknown, import_status),
        session_checked_at: "not checked yet",
        session_profile: BrowserProfileImport.profile_name(),
        session_locale: CareerSession.locale(),
        browser_profiles: profiles,
        personal_profile: personal,
        import_status: import_status,
        import_state: :idle,
        import_message: import_message(personal, import_status),
        confirm_remove: false
      )

    if connected?(socket), do: send(self(), :check_session)

    {:ok, socket}
  end

  def handle_event("import_profile", _params, socket) do
    if socket.assigns.import_state == :importing do
      {:noreply, socket}
    else
      parent = self()

      task =
        Task.async(fn ->
          result = BrowserProfileImport.import_personal()
          send(parent, {:import_finished, result})
          result
        end)

      {:noreply,
       assign(socket,
         import_state: :importing,
         import_message: "Importing Brave Personal profile data. Caches are excluded.",
         import_task: task.ref
       )}
    end
  end

  def handle_event("open_personal", _params, socket) do
    send(self(), :check_session)

    {:noreply,
     assign(socket,
       import_message:
         "Embedded Personal surface is below. Session state is checked from visible markers."
     )}
  end

  def handle_event("refresh_session", _params, socket) do
    send(self(), :check_session)
    {:noreply, socket}
  end

  def handle_event("remove_import", _params, socket) do
    if socket.assigns.confirm_remove do
      case BrowserProfileImport.remove_import([], true) do
        :ok ->
          {:noreply,
           assign(socket,
             import_status: nil,
             confirm_remove: false,
             import_message:
               "Imported copy removed. The original Brave Personal profile was not touched."
           )}

        {:error, reason} ->
          {:noreply,
           assign(socket, import_message: "Could not remove import: #{inspect(reason)}")}
      end
    else
      {:noreply,
       assign(socket,
         confirm_remove: true,
         import_message:
           "Confirm removal of the imported copy. The original profile stays untouched."
       )}
    end
  end

  def handle_info(:check_session, socket) do
    check = BrowserProfileImport.check_session()

    {:noreply,
     assign(socket,
       session_state: check.state,
       session_label: CareerSession.label(check.state),
       session_action: session_action(check.state, socket.assigns.import_status),
       session_checked_at: check.checked_at
     )}
  end

  def handle_info({:import_finished, {:ok, metadata}}, socket) do
    send(self(), :check_session)

    {:noreply,
     assign(socket,
       import_state: :idle,
       import_status: Map.put(metadata, "state", "imported"),
       confirm_remove: false,
       import_message:
         "Imported #{metadata["files"]} files (#{format_bytes(metadata["bytes"])}). " <>
           "Skipped locked or unreadable: #{metadata["skipped_locked_or_unreadable"]}. " <>
           "The embedded Personal surface below uses the signed-in session."
     )}
  end

  def handle_info({:import_finished, {:error, reason}}, socket) do
    {:noreply,
     assign(socket,
       import_state: :idle,
       import_message: "Import did not finish: #{inspect(reason)}"
     )}
  end

  def handle_info({ref, _result}, socket) when is_reference(ref) do
    Process.demonitor(ref, [:flush])
    {:noreply, socket}
  end

  def handle_info({:DOWN, _ref, :process, _pid, _reason}, socket) do
    {:noreply, socket}
  end

  def format_bytes(bytes) when is_integer(bytes) and bytes >= 1_048_576 do
    "#{Float.round(bytes / 1_048_576, 1)} MB"
  end

  def format_bytes(bytes) when is_integer(bytes) and bytes >= 1_024 do
    "#{Float.round(bytes / 1_024, 1)} KB"
  end

  def format_bytes(bytes) when is_integer(bytes), do: "#{bytes} B"
  def format_bytes(_bytes), do: "unknown size"

  defp direction(objective) do
    objective
    |> to_string()
    |> String.split()
    |> Enum.join(" ")
    |> String.slice(0, 160)
    |> case do
      "" -> {@default_to_discover, "ready to collect, default direction"}
      value -> {value, "ready to collect"}
    end
  end

  defp import_message(nil, _status),
    do: "Brave Personal profile was not detected on this machine."

  defp import_message(_personal, %{"state" => "imported"} = status) do
    "Brave Personal imported at #{status["imported_at"]}: #{status["files"]} files, " <>
      "#{format_bytes(status["bytes"])}. The signed-in session is embedded below from the original profile."
  end

  defp import_message(_personal, %{"state" => "present_without_metadata"}),
    do: "An imported Brave Personal copy is present. Reimport to record fresh metadata."

  defp import_message(_personal, _status),
    do: "Brave Personal detected. Import copies profile data without reading credential values."

  defp session_action(:active, _status),
    do: "Original Brave Personal profile is signed in. No credential was read or exported."

  defp session_action(:expired, _status),
    do: "Sign in manually in Brave Personal. Checkpoint and 2FA stay manual."

  defp session_action(_state, %{"state" => "imported"}),
    do: "Embedded Personal surface is below. The session stays in the original Brave profile."

  defp session_action(_state, _status),
    do:
      "Import Brave Personal, then the embedded surface opens below. No new sign-in is requested here."
end
