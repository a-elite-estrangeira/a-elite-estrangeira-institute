defmodule AEliteEstrangeiraWeb.Api.SurfaceEventController do
  use AEliteEstrangeiraWeb, :controller

  @max_steps 50
  @timeout_ms 120_000
  @actions ~w(open_folder create_text_document rename close_window)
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
    with {:ok, python} <- find_python(),
         {:ok, tool} <- find_tool() do
      encoded = steps |> Jason.encode!() |> Base.encode64()
      run_operator(python, tool, encoded)
    else
      {:error, message} -> %{ok: false, error: message}
    end
  end

  defp run_operator(python, tool, encoded) do
    task =
      Task.async(fn ->
        System.cmd(python, ["-I", tool, "surface_run", encoded],
          stderr_to_stdout: true
        )
      end)

    case Task.yield(task, @timeout_ms) || Task.shutdown(task) do
      {:ok, {output, _status}} -> decode_output(output)
      _ -> %{ok: false, error: "surface event timed out"}
    end
  rescue
    error -> %{ok: false, error: Exception.message(error)}
  end

  defp decode_output(output) do
    output
    |> String.split("\n", trim: true)
    |> List.last()
    |> case do
      nil -> %{ok: false, error: "operator returned no output"}
      line -> Jason.decode!(line)
    end
  rescue
    _ -> %{ok: false, error: "operator returned invalid output"}
  end

  defp find_python do
    cond do
      path = System.find_executable("python") -> {:ok, path}
      path = System.find_executable("py") -> {:ok, path}
      true -> {:error, "python not found on this machine"}
    end
  end

  defp find_tool do
    candidates =
      [System.get_env("ELITE_OPERATOR_TOOL")] ++
        ancestor_candidates(File.cwd!()) ++
        ancestor_candidates(priv_dir())

    case Enum.find(candidates, &(&1 && File.exists?(&1))) do
      nil -> {:error, "operator tool not found"}
      path -> {:ok, path}
    end
  end

  defp priv_dir do
    :a_elite_estrangeira |> :code.priv_dir() |> to_string()
  rescue
    _ -> File.cwd!()
  end

  defp ancestor_candidates(dir) do
    dir
    |> Stream.iterate(&Path.dirname/1)
    |> Enum.take(9)
    |> Enum.uniq()
    |> Enum.map(&Path.join([&1, "tools", "external-prototype", "cdp.py"]))
  end
end
