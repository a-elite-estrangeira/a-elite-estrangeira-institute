defmodule AEliteEstrangeira.OperatorTool do
  @moduledoc false

  def run(command, payload, timeout_ms, opts \\ [])
      when is_binary(command) and is_integer(timeout_ms) do
    with {:ok, python} <- find_python(),
         {:ok, tool} <- find_tool() do
      encoded = payload |> Jason.encode!() |> Base.encode64()
      run_operator(python, tool, command, encoded, timeout_ms, opts)
    end
  end

  defp run_operator(python, tool, command, encoded, timeout_ms, opts) do
    task =
      Task.async(fn ->
        System.cmd(python, ["-I", tool, command, encoded], stderr_to_stdout: true)
      end)

    case Task.yield(task, timeout_ms) || Task.shutdown(task) do
      {:ok, {output, _status}} -> decode_output(output)
      _ -> {:error, Keyword.get(opts, :timeout_error, "operator timed out")}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp decode_output(output) do
    output
    |> String.split("\n", trim: true)
    |> List.last()
    |> case do
      nil -> {:error, "operator returned no output"}
      line -> {:ok, Jason.decode!(line)}
    end
  rescue
    _ -> {:error, "operator returned invalid output"}
  end

  defp find_python do
    cond do
      path = System.find_executable("python") -> {:ok, path}
      path = System.find_executable("py") -> {:ok, path}
      path = System.find_executable("python3") -> {:ok, path}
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
