defmodule AEliteEstrangeira.Probe do
  @moduledoc false

  @spec tcp(String.t(), :inet.port_number(), timeout()) ::
          {:ok, non_neg_integer()} | {:error, term()}
  def tcp(host, port, timeout \\ 2_000) when is_binary(host) and is_integer(port) do
    started = System.monotonic_time(:millisecond)

    case :gen_tcp.connect(String.to_charlist(host), port, [:binary, active: false], timeout) do
      {:ok, socket} ->
        :gen_tcp.close(socket)
        {:ok, System.monotonic_time(:millisecond) - started}

      {:error, reason} ->
        {:error, reason}
    end
  end

  @spec http_status(String.t(), timeout()) :: {:ok, non_neg_integer()} | {:error, term()}
  def http_status(url, timeout \\ 5_000) when is_binary(url) do
    request = {String.to_charlist(url), []}

    case :httpc.request(:get, request, [timeout: timeout, autoredirect: false], []) do
      {:ok, {{_version, status, _phrase}, _headers, _body}} -> {:ok, status}
      {:error, reason} -> {:error, reason}
    end
  end

  @spec sweep([{String.t(), :inet.port_number()}], pos_integer()) :: list()
  def sweep(targets, max_concurrency \\ 16) when is_list(targets) do
    targets
    |> Task.async_stream(
      fn {host, port} -> {{host, port}, tcp(host, port)} end,
      max_concurrency: max_concurrency,
      timeout: 5_000,
      on_timeout: :kill_task,
      ordered: false
    )
    |> Enum.map(fn
      {:ok, result} -> result
      {:exit, reason} -> {:error, reason}
    end)
  end
end
