defmodule AEliteEstrangeiraWeb.Api.SurfaceEventController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.CareerFileExplorer
  alias AEliteEstrangeira.CareerJobSearch
  alias AEliteEstrangeira.Microtask
  alias AEliteEstrangeira.CareerResume
  alias AEliteEstrangeira.OperatorCommand

  @max_steps 50
  @timeout_ms 120_000
  @drop_timeout_ms 300_000
  @job_timeout_ms 600_000
  @micro_actions Microtask.actions()
  @actions ~w(open_folder create_text_document rename close_window select_resume drop_resume configure_job_filters search_jobs collect_jobs apply_jobs) ++
             @micro_actions
  @job_actions ~w(configure_job_filters search_jobs collect_jobs apply_jobs)
  @job_phases %{
    "configure_job_filters" => "configure_filters",
    "search_jobs" => "search",
    "collect_jobs" => "collect",
    "apply_jobs" => "apply"
  }
  @variants ~w(full lean)
  @folders ~w(Downloads Documents Desktop)
  @name_pattern ~r/^[A-Za-z0-9][A-Za-z0-9 ._-]*\.txt$/

  def run(conn, %{"steps" => steps}) when is_list(steps) do
    case validate_steps(steps) do
      :ok -> json(conn, execute(steps))
      {:error, message} -> conn |> put_status(422) |> json(%{ok: false, error: message})
    end
  end

  def run(conn, _params) do
    conn |> put_status(422) |> json(%{ok: false, error: "steps must be a list"})
  end

  defp validate_steps(steps) when length(steps) < 1 or length(steps) > @max_steps do
    {:error, "steps must contain 1-#{@max_steps} items"}
  end

  defp validate_steps(steps) do
    Enum.reduce_while(steps, :ok, fn step, :ok ->
      case validate_step(step) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp validate_step(%{"action" => "open_folder", "folder" => folder})
       when folder in @folders,
       do: :ok

  defp validate_step(%{"action" => "create_text_document", "name" => name}),
    do: validate_name(name)

  defp validate_step(%{"action" => "rename", "from" => from, "to" => to}) do
    with :ok <- validate_from(from), do: validate_name(to)
  end

  defp validate_step(%{"action" => "close_window"}), do: :ok

  defp validate_step(%{"action" => action, "variant" => variant})
       when action in ["select_resume", "drop_resume"] and variant in @variants,
       do: :ok

  defp validate_step(%{"action" => action} = step) when action in @job_actions do
    params =
      step
      |> Map.take(["query", "location", "filters", "limit", "max_applications"])
      |> Map.put("phase", @job_phases[action])
      |> Map.put("apply", action == "apply_jobs")

    case CareerJobSearch.config(params) do
      {:ok, _config} -> :ok
      {:error, message} -> {:error, message}
    end
  end

  defp validate_step(%{"action" => action} = step) when action in @micro_actions do
    if map_size(step) == 1,
      do: :ok,
      else: {:error, "invalid parameters for #{action}"}
  end

  defp validate_step(%{"action" => action}) when action in @actions,
    do: {:error, "invalid parameters for #{action}"}

  defp validate_step(_step), do: {:error, "surface action not allowed"}

  defp validate_from("current"), do: :ok
  defp validate_from(name), do: validate_name(name)

  defp validate_name(name) when is_binary(name) do
    if Regex.match?(@name_pattern, name) and not String.contains?(name, "..") do
      :ok
    else
      {:error, "surface name not allowed: #{name}"}
    end
  end

  defp validate_name(_name), do: {:error, "surface name not allowed"}

  defp execute(steps) do
    started = System.monotonic_time(:millisecond)

    {reports, ok} =
      steps
      |> Enum.chunk_by(&step_kind/1)
      |> Enum.reduce({[], true}, fn chunk, {reports, ok} ->
        if ok do
          {chunk_reports, chunk_ok} = execute_chunk(chunk)
          {reports ++ chunk_reports, chunk_ok}
        else
          {reports, false}
        end
      end)

    %{
      ok: ok,
      total_ms: System.monotonic_time(:millisecond) - started,
      steps: reports,
      final: final_detail(reports),
      folder: "Career Control"
    }
  end

  defp step_kind(%{"action" => action}) when action in ["select_resume", "drop_resume"],
    do: :resume

  defp step_kind(%{"action" => action}) when action in @job_actions, do: :job
  defp step_kind(%{"action" => action}) when action in @micro_actions, do: :microtask
  defp step_kind(_step), do: :surface

  defp execute_chunk([%{"action" => action} | _] = chunk)
       when action in ["select_resume", "drop_resume"] do
    Enum.reduce_while(chunk, {[], true}, fn step, {reports, _ok} ->
      report = execute_resume_step(step)
      reports = reports ++ [report]
      if report.ok, do: {:cont, {reports, true}}, else: {:halt, {reports, false}}
    end)
  end

  defp execute_chunk([%{"action" => action} | _] = chunk)
       when action in @job_actions do
    Enum.reduce_while(chunk, {[], true}, fn step, {reports, _ok} ->
      report = execute_job_step(step)
      reports = reports ++ [report]
      if report.ok, do: {:cont, {reports, true}}, else: {:halt, {reports, false}}
    end)
  end

  defp execute_chunk([%{"action" => action} | _] = chunk)
       when action in @micro_actions do
    Enum.reduce_while(chunk, {[], true}, fn step, {reports, _ok} ->
      case Microtask.run(step["action"]) do
        {:ok, report} ->
          {:cont, {reports ++ [report], true}}

        {:error, message} ->
          {:halt,
           {reports ++
              [
                step_report(
                  step["action"],
                  {:error, message},
                  System.monotonic_time(:millisecond)
                )
              ], false}}
      end
    end)
  end

  defp execute_chunk(steps) do
    case OperatorCommand.run("surface_run", steps, @timeout_ms,
           timeout_error: "surface event timed out"
         ) do
      {:ok, result} when is_map(result) ->
        reports =
          Enum.map(result["steps"] || [], fn step ->
            %{
              action: step["action"],
              ok: step["ok"] == true,
              ms: step["ms"] || 0,
              detail: step["detail"] || ""
            }
          end)

        {reports, result["ok"] == true}

      {:ok, _result} ->
        {[%{action: "surface_run", ok: false, ms: 0, detail: "operator returned invalid output"}],
         false}

      {:error, message} ->
        {[%{action: "surface_run", ok: false, ms: 0, detail: message}], false}
    end
  end

  defp execute_resume_step(%{"action" => "select_resume", "variant" => variant}) do
    started = System.monotonic_time(:millisecond)

    detail =
      with {:ok, generated} <- CareerResume.generate(dir: CareerResume.configured_dir()),
           resume when not is_nil(resume) <-
             Enum.find(generated.resumes, &(&1.variant == variant)),
           {:ok, _result} <-
             CareerFileExplorer.select(resume.path, resume_dir: CareerResume.configured_dir()) do
        {:ok, "selected #{resume.name} in the internal explorer"}
      else
        nil -> {:error, "resume variant not generated: #{variant}"}
        {:error, reason} -> {:error, "selection failed: #{inspect(reason)}"}
      end

    step_report("select_resume", detail, started)
  end

  defp execute_resume_step(%{"action" => "drop_resume", "variant" => variant}) do
    started = System.monotonic_time(:millisecond)

    detail =
      with {:ok, generated} <- CareerResume.generate(dir: CareerResume.configured_dir()),
           resume when not is_nil(resume) <-
             Enum.find(generated.resumes, &(&1.variant == variant)),
           {:ok, _result} <-
             CareerFileExplorer.select(resume.path, resume_dir: CareerResume.configured_dir()),
           {:ok, result} when is_map(result) <-
             OperatorCommand.run(
               "resume_swap",
               %{files: [resume.path], method: "drop"},
               @drop_timeout_ms,
               timeout_error: "resume drop timed out"
             ) do
        if result["ok"] == true do
          ring = List.first(result["rings"] || %{})

          {:ok,
           "dropped #{resume.name} on the external page, saved and verified " <>
             "(route #{result["route"]}, method #{ring["method"]}, " <>
             "#{ring["elapsed_ms"]}ms, recoveries #{ring["recoveries"]})"}
        else
          {:error, "drop blocked: #{result["error"]}"}
        end
      else
        nil -> {:error, "resume variant not generated: #{variant}"}
        {:error, reason} -> {:error, "drop failed: #{inspect(reason)}"}
        {:ok, _result} -> {:error, "operator returned invalid output"}
      end

    step_report("drop_resume", detail, started)
  end

  defp execute_job_step(%{"action" => action} = step) do
    started = System.monotonic_time(:millisecond)

    params =
      step
      |> Map.take(["query", "location", "filters", "limit", "max_applications"])
      |> Map.put("phase", @job_phases[action])
      |> Map.put("apply", action == "apply_jobs")

    detail =
      with {:ok, config} <- CareerJobSearch.config(params),
           {:ok, result} when is_map(result) <-
             OperatorCommand.run("job_search", config, @job_timeout_ms,
               timeout_error: "job search timed out"
             ) do
        if result["ok"] == true do
          {:ok, job_step_detail(action, config, result)}
        else
          {:error, "job step blocked: #{result["error"]}"}
        end
      else
        {:error, reason} -> {:error, "job step failed: #{reason}"}
        {:ok, _result} -> {:error, "operator returned invalid output"}
      end

    step_report(action, detail, started)
  end

  defp job_step_detail("configure_job_filters", config, result) do
    ring = ring_named(result, "configure_filters")
    applied = length(ring["applied"] || [])
    missing = length(ring["missing"] || [])

    "configured job filters for \"#{config["query"]}\" in #{config["location"]}: " <>
      "#{applied} applied, #{missing} missing, modal #{ring["modal_open"]}"
  end

  defp job_step_detail("search_jobs", config, result) do
    ring = ring_named(result, "search")

    "searched \"#{config["query"]}\" in #{config["location"]}: " <>
      "#{ring["results_count"] || "unknown"} results, #{ring["cards_visible"] || 0} cards visible"
  end

  defp job_step_detail("collect_jobs", _config, result) do
    titles =
      (result["jobs"] || [])
      |> Enum.take(5)
      |> Enum.map_join(", ", & &1["title"])

    "collected #{result["count"] || 0} jobs ranked by profile match: #{titles}"
  end

  defp job_step_detail("apply_jobs", config, result) do
    applications = result["applications"] || []

    sent =
      applications
      |> Enum.filter(&(&1["status"] == "sent" and &1["verified"] == true))
      |> Enum.map_join(", ", &"#{&1["title"]} at #{&1["company"]}")

    blocked =
      Enum.count(applications, &(&1["status"] == "blocked_question"))

    "applied to #{result["sent_count"] || 0}/#{config["max_applications"]} verified " <>
      "Easy Apply jobs: #{sent}; #{blocked} stopped on an unproven question"
  end

  defp ring_named(result, name) do
    Enum.find(result["rings"] || [], %{}, &(&1["ring"] == name))
  end

  defp step_report(action, {:ok, detail}, started) do
    %{action: action, ok: true, ms: System.monotonic_time(:millisecond) - started, detail: detail}
  end

  defp step_report(action, {:error, detail}, started) do
    %{
      action: action,
      ok: false,
      ms: System.monotonic_time(:millisecond) - started,
      detail: detail
    }
  end

  defp final_detail(reports) do
    case List.last(reports) do
      %{detail: detail} -> detail
      _ -> nil
    end
  end
end
