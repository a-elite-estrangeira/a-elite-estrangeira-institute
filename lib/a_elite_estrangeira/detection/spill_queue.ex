defmodule AEliteEstrangeira.Detection.SpillQueue do
  @moduledoc false

  def enqueue(dir, payload) do
    name = "#{System.system_time(:millisecond)}-#{:erlang.unique_integer([:positive])}.json"
    tmp = Path.join(dir, name <> ".tmp")

    with :ok <- File.mkdir_p(dir),
         :ok <- File.write(tmp, payload),
         :ok <- File.rename(tmp, Path.join(dir, name)) do
      {:ok, name}
    end
  end

  def drain(dir, fun, limit \\ 100) do
    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.sort()
        |> Enum.reject(&String.ends_with?(&1, ".tmp"))
        |> Enum.take(limit)
        |> Enum.flat_map(fn name ->
          path = Path.join(dir, name)

          case File.read(path) do
            {:ok, payload} ->
              case fun.(payload) do
                :ok ->
                  File.rm(path)
                  [:ok]

                {:ok, _} = result ->
                  File.rm(path)
                  [result]

                other ->
                  [other]
              end

            {:error, _reason} ->
              []
          end
        end)

      {:error, _reason} ->
        []
    end
  end
end
