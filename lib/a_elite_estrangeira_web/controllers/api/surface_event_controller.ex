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
    case AEliteEstrangeira.OperatorTool.run("surface_run", steps, @timeout_ms,
           timeout_error: "surface event timed out"
         ) do
      {:ok, result} -> result
      {:error, message} -> %{ok: false, error: message}
    end
  end
end
