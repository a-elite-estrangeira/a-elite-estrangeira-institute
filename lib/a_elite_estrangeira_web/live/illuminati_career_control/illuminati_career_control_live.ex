defmodule AEliteEstrangeiraWeb.IlluminatiCareerControlLive do
  @moduledoc false

  use AEliteEstrangeiraWeb, :live_view

  alias AEliteEstrangeira.BrowserProfileImport
  alias AEliteEstrangeira.CareerFileExplorer
  alias AEliteEstrangeira.CareerResume
  alias AEliteEstrangeira.CareerSession

  @impl true
  def mount(params, _session, socket) do
    direction = CareerSession.direction(params["objective"])
    to_discover = direction.to_discover
    check = direction.check
    profiles = BrowserProfileImport.detect()
    personal = Enum.find(profiles, &(&1.name == BrowserProfileImport.profile_name()))
    import_status = BrowserProfileImport.import_status()

    socket =
      assign(socket,
        direction_known: direction.known,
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
        confirm_remove: false,
        explorer: nil,
        explorer_error: nil
      )

    if connected?(socket), do: send(self(), :check_session)

    {:ok, socket}
  end

  @impl true
  def handle_params(params, _uri, socket) do
    if socket.assigns.live_action == :files do
      {:noreply, load_explorer(socket, params["path"])}
    else
      {:noreply, socket}
    end
  end

  @impl true
  def handle_event("open_folder", %{"path" => path}, socket) do
    {:noreply, load_explorer(socket, path)}
  end

  def handle_event("select_file", %{"path" => path}, socket) do
    case CareerFileExplorer.select(path, resume_dir: resume_dir()) do
      {:ok, _result} ->
        {:noreply, load_explorer(socket, current_explorer_path(socket))}

      {:error, reason} ->
        {:noreply, assign(socket, explorer_error: "Selection refused: #{inspect(reason)}")}
    end
  end

  def handle_event("clear_selection", _params, socket) do
    CareerFileExplorer.clear_selection(resume_dir: resume_dir())
    {:noreply, load_explorer(socket, current_explorer_path(socket))}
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

  @impl true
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

  def handle_info({:DOWN, ref, :process, _pid, reason}, socket) do
    if socket.assigns.import_state == :importing and socket.assigns[:import_task] == ref do
      {:noreply,
       assign(socket,
         import_state: :idle,
         import_task: nil,
         import_message:
           "Import stopped before finishing: #{inspect(reason)}. It can be started again."
       )}
    else
      {:noreply, socket}
    end
  end

  def format_bytes(bytes) when is_integer(bytes) and bytes >= 1_048_576 do
    "#{Float.round(bytes / 1_048_576, 1)} MB"
  end

  def format_bytes(bytes) when is_integer(bytes) and bytes >= 1_024 do
    "#{Float.round(bytes / 1_024, 1)} KB"
  end

  def format_bytes(bytes) when is_integer(bytes), do: "#{bytes} B"
  def format_bytes(_bytes), do: "unknown size"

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

  defp resume_dir do
    Application.get_env(:a_elite_estrangeira, :career_resume_dir) || CareerResume.default_dir()
  end

  defp current_explorer_path(socket) do
    case socket.assigns.explorer do
      %{path: path} -> path
      _ -> nil
    end
  end

  defp load_explorer(socket, path) do
    case CareerFileExplorer.list(path, resume_dir: resume_dir()) do
      {:ok, listing} ->
        assign(socket, explorer: listing, explorer_error: nil)

      {:error, reason} ->
        assign(socket, explorer: nil, explorer_error: "Cannot open: #{inspect(reason)}")
    end
  end
end
