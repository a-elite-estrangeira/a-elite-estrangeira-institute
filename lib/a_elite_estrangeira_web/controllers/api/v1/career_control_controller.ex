defmodule AEliteEstrangeiraWeb.Api.V1.CareerControlController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.BrowserProfileImport
  alias AEliteEstrangeira.CareerFileExplorer
  alias AEliteEstrangeira.CareerResume
  alias AEliteEstrangeira.CareerSession
  alias AEliteEstrangeira.OperatorTool

  @actions [
    "import",
    "check_session",
    "remove_import",
    "generate_resumes",
    "swap_resumes",
    "list_files",
    "select_file",
    "clear_selection"
  ]
  @swap_timeout_ms 420_000

  def index(conn, params) do
    json(conn, overview(params["objective"]))
  end

  def run_action(conn, %{"action" => "import"}) do
    Task.Supervisor.start_child(AEliteEstrangeira.TaskSupervisor, fn ->
      BrowserProfileImport.import_personal()
    end)

    conn
    |> put_status(202)
    |> json(%{action: "import", state: "importing", overview: overview(nil)})
  end

  def run_action(conn, %{"action" => "check_session"}) do
    json(conn, %{action: "check_session", overview: overview(nil)})
  end

  def run_action(conn, %{"action" => "remove_import", "confirm" => true}) do
    case BrowserProfileImport.remove_import([], true) do
      :ok ->
        json(conn, %{action: "remove_import", state: "removed", overview: overview(nil)})

      {:error, reason} ->
        json(conn, %{action: "remove_import", state: "error", error: inspect(reason)})
    end
  end

  def run_action(conn, %{"action" => "remove_import"}) do
    conn
    |> put_status(422)
    |> json(%{action: "remove_import", state: "confirmation_required"})
  end

  def run_action(conn, %{"action" => "generate_resumes"}) do
    case CareerResume.generate(dir: resume_dir()) do
      {:ok, generated} ->
        json(conn, %{
          action: "generate_resumes",
          ok: true,
          state: "generated",
          dir: generated.dir,
          generated_at: generated.generated_at,
          resumes: generated.resumes,
          overview: overview(nil)
        })

      {:error, reason} ->
        conn
        |> put_status(500)
        |> json(%{
          action: "generate_resumes",
          ok: false,
          state: "error",
          error: "resume generation failed: #{inspect(reason)}"
        })
    end
  end

  def run_action(conn, %{"action" => "list_files"} = params) do
    case CareerFileExplorer.list(params["path"], resume_dir: resume_dir()) do
      {:ok, listing} ->
        json(conn, %{action: "list_files", ok: true, explorer: listing})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{action: "list_files", ok: false, error: inspect(reason)})
    end
  end

  def run_action(conn, %{"action" => "select_file", "path" => path}) do
    case CareerFileExplorer.select(path, resume_dir: resume_dir()) do
      {:ok, result} ->
        json(conn, %{action: "select_file", ok: true, selected: result.selected})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{action: "select_file", ok: false, error: inspect(reason)})
    end
  end

  def run_action(conn, %{"action" => "clear_selection"}) do
    {:ok, result} = CareerFileExplorer.clear_selection(resume_dir: resume_dir())
    json(conn, %{action: "clear_selection", ok: true, selected: result.selected})
  end

  def run_action(conn, %{"action" => "swap_resumes"}) do
    case CareerFileExplorer.selected_paths(resume_dir: resume_dir()) do
      [] ->
        case CareerResume.generate(dir: resume_dir()) do
          {:ok, generated} ->
            json(conn, swap(generated))

          {:error, reason} ->
            json(conn, swap_error([], "resume generation failed: #{inspect(reason)}"))
        end

      paths ->
        resumes =
          Enum.map(paths, fn path ->
            %{name: Path.basename(path), path: path, variant: "selected"}
          end)

        json(conn, swap(%{resumes: resumes}))
    end
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: @actions})
  end

  defp swap(generated) do
    files = Enum.map(generated.resumes, & &1.path)

    case OperatorTool.run("resume_swap", %{files: files}, @swap_timeout_ms,
           timeout_error: "resume swap timed out"
         ) do
      {:ok, result} when is_map(result) -> swap_result(generated, result)
      {:ok, _result} -> swap_error(generated.resumes, "operator returned invalid output")
      {:error, message} -> swap_error(generated.resumes, message)
    end
  end

  defp swap_result(generated, result) do
    ok = result["ok"] != false

    %{
      action: "swap_resumes",
      ok: ok,
      state: if(ok, do: "swapped", else: "error"),
      resumes: generated.resumes,
      rings: result["rings"],
      attached: attached(result["attached"]),
      elapsed: result["elapsed"] || result["elapsed_ms"] || result["elapsed_seconds"],
      operator: result,
      overview: overview(nil)
    }
    |> put_operator_error(result, ok)
  end

  defp put_operator_error(response, _result, true), do: response

  defp put_operator_error(response, result, false) do
    Map.put(response, :error, error_text(result["error"]))
  end

  defp swap_error(resumes, message) do
    %{
      action: "swap_resumes",
      ok: false,
      state: "error",
      error: message,
      resumes: resumes,
      rings: nil,
      attached: [],
      elapsed: nil,
      overview: overview(nil)
    }
  end

  defp attached(names) when is_list(names), do: CareerResume.parse_state(names)
  defp attached(value), do: value

  defp error_text(error) when is_binary(error), do: error
  defp error_text(nil), do: "operator reported failure"
  defp error_text(error), do: inspect(error)

  defp resume_dir do
    Application.get_env(:a_elite_estrangeira, :career_resume_dir) || CareerResume.default_dir()
  end

  defp overview(objective) do
    profiles = BrowserProfileImport.detect()
    personal = Enum.find(profiles, &(&1.name == BrowserProfileImport.profile_name()))
    check = BrowserProfileImport.check_session()

    %{
      direction: CareerSession.direction(objective),
      session: %{
        state: check.state,
        label: CareerSession.label(check.state),
        action: CareerSession.action(check.state),
        checked_at: check.checked_at,
        profile: CareerSession.profile_name(),
        locale: CareerSession.locale()
      },
      profiles: Enum.map(profiles, &Map.delete(&1, :path)),
      personal_detected: personal != nil,
      import_status: BrowserProfileImport.import_status(),
      resumes: CareerResume.existing(dir: resume_dir()),
      explorer: %{
        roots: CareerFileExplorer.roots(resume_dir: resume_dir()),
        selected: CareerFileExplorer.selected(resume_dir: resume_dir())
      },
      actions: @actions
    }
  end
end
