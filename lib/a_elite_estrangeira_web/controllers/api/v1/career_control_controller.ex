defmodule AEliteEstrangeiraWeb.Api.V1.CareerControlController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.BrowserProfileImport
  alias AEliteEstrangeira.CareerFileExplorer
  alias AEliteEstrangeira.CareerJobSearch
  alias AEliteEstrangeira.CareerResume
  alias AEliteEstrangeira.CareerSession
  alias AEliteEstrangeira.OperatorCommand

  @actions [
    "import",
    "check_session",
    "remove_import",
    "generate_resumes",
    "swap_resumes",
    "search_jobs",
    "apply_jobs",
    "list_files",
    "select_file",
    "clear_selection"
  ]
  @swap_timeout_ms 420_000
  @job_search_timeout_ms 600_000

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
    case CareerResume.generate(dir: CareerResume.configured_dir()) do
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
    case CareerFileExplorer.list(params["path"], resume_dir: CareerResume.configured_dir()) do
      {:ok, listing} ->
        json(conn, %{action: "list_files", ok: true, explorer: listing})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{action: "list_files", ok: false, error: inspect(reason)})
    end
  end

  def run_action(conn, %{"action" => "select_file", "path" => path}) do
    case CareerFileExplorer.select(path, resume_dir: CareerResume.configured_dir()) do
      {:ok, result} ->
        json(conn, %{action: "select_file", ok: true, selected: result.selected})

      {:error, reason} ->
        conn
        |> put_status(422)
        |> json(%{action: "select_file", ok: false, error: inspect(reason)})
    end
  end

  def run_action(conn, %{"action" => "clear_selection"}) do
    {:ok, result} = CareerFileExplorer.clear_selection(resume_dir: CareerResume.configured_dir())
    json(conn, %{action: "clear_selection", ok: true, selected: result.selected})
  end

  def run_action(conn, %{"action" => "swap_resumes"}) do
    case CareerFileExplorer.selected_paths(resume_dir: CareerResume.configured_dir()) do
      [] ->
        case CareerResume.generate(dir: CareerResume.configured_dir()) do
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

  def run_action(conn, %{"action" => "search_jobs"} = params) do
    json(conn, job_search(params, "search_jobs"))
  end

  def run_action(conn, %{"action" => "apply_jobs"} = params) do
    json(conn, job_search(Map.put(params, "phase", "apply"), "apply_jobs"))
  end

  def run_action(conn, _params) do
    conn
    |> put_status(422)
    |> json(%{error: "unknown action", actions: @actions})
  end

  defp job_search(params, action) do
    started = System.monotonic_time(:millisecond)

    case CareerJobSearch.config(params) do
      {:ok, config} ->
        case OperatorCommand.run("job_search", config, @job_search_timeout_ms,
               timeout_error: "job search timed out"
             ) do
          {:ok, result} when is_map(result) ->
            ok = result["ok"] == true

            %{
              action: action,
              ok: ok,
              state: if(ok, do: "searched", else: "error"),
              query: config["query"],
              location: config["location"],
              filters: config["filters"],
              limit: config["limit"],
              apply: config["apply"],
              max_applications: config["max_applications"],
              phase: config["phase"],
              jobs: result["jobs"] || [],
              count: result["count"] || length(result["jobs"] || []),
              applications: result["applications"] || [],
              sent_count: result["sent_count"] || 0,
              tracker: result["tracker"] || %{},
              database: result["database"] || %{},
              rings: result["rings"] || [],
              recoveries: result["recoveries"] || [],
              elapsed_ms:
                result["elapsed_ms"] ||
                  System.monotonic_time(:millisecond) - started,
              operator: result,
              overview: overview(nil)
            }
            |> put_operator_error(result, ok)

          {:ok, _result} ->
            job_search_error(action, config, "operator returned invalid output", started)

          {:error, message} ->
            job_search_error(action, config, message, started)
        end

      {:error, message} ->
        %{
          action: action,
          ok: false,
          state: "error",
          error: message,
          jobs: [],
          count: 0,
          applications: [],
          sent_count: 0,
          rings: [],
          elapsed_ms: System.monotonic_time(:millisecond) - started
        }
    end
  end

  defp job_search_error(action, config, message, started) do
    %{
      action: action,
      ok: false,
      state: "error",
      error: message,
      query: config["query"],
      location: config["location"],
      filters: config["filters"],
      jobs: [],
      count: 0,
      applications: [],
      sent_count: 0,
      rings: [],
      elapsed_ms: System.monotonic_time(:millisecond) - started,
      overview: overview(nil)
    }
  end

  defp swap(generated) do
    files = Enum.map(generated.resumes, & &1.path)

    case OperatorCommand.run("resume_swap", %{files: files}, @swap_timeout_ms,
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
      personal_detected: not is_nil(personal),
      import_status: BrowserProfileImport.import_status(),
      resumes: CareerResume.existing(dir: CareerResume.configured_dir()),
      explorer: %{
        roots: CareerFileExplorer.roots(resume_dir: CareerResume.configured_dir()),
        selected: CareerFileExplorer.selected(resume_dir: CareerResume.configured_dir())
      },
      actions: @actions
    }
  end
end
