defmodule AEliteEstrangeira.Toolkit do
  @moduledoc false

  @spec image_kind(binary()) :: {:ok, atom()} | {:error, :unknown}
  def image_kind(<<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, _rest::binary>> = data) do
    if ends_with?(data, <<0, 0, 0, 0, "IEND", 0xAE, 0x42, 0x60, 0x82>>) do
      {:ok, :png}
    else
      {:error, :unknown}
    end
  end

  def image_kind(<<0xFF, 0xD8, 0xFF, _rest::binary>> = data) do
    if ends_with?(data, <<0xFF, 0xD9>>), do: {:ok, :jpeg}, else: {:error, :unknown}
  end

  def image_kind(<<header::binary-size(6), _rest::binary>> = data)
      when header in ["GIF87a", "GIF89a"] do
    if ends_with?(data, <<0x3B>>), do: {:ok, :gif}, else: {:error, :unknown}
  end

  def image_kind(_other), do: {:error, :unknown}

  @spec png_size(binary()) :: {:ok, {pos_integer(), pos_integer()}} | {:error, :not_png}
  def png_size(
        <<0x89, "PNG", 0x0D, 0x0A, 0x1A, 0x0A, 13::32, "IHDR", width::32, height::32,
          _rest::binary>>
      )
      when width > 0 and height > 0 do
    {:ok, {width, height}}
  end

  def png_size(_other), do: {:error, :not_png}

  defp ends_with?(data, suffix) do
    size = byte_size(suffix)
    byte_size(data) >= size and binary_part(data, byte_size(data) - size, size) == suffix
  end

  @spec report_csv([[term()]]) :: String.t()
  def report_csv(rows) when is_list(rows) do
    rows
    |> Enum.map(fn row -> row |> Enum.map(&csv_cell/1) |> Enum.join(",") end)
    |> Enum.join("\n")
  end

  @spec run_port(String.t(), [String.t()], timeout()) :: {:ok, binary()} | {:error, term()}
  def run_port(executable, args, timeout \\ 10_000)
      when is_binary(executable) and is_list(args) do
    case System.find_executable(executable) do
      nil ->
        {:error, :not_found}

      path ->
        port = Port.open({:spawn_executable, path}, [:binary, :exit_status, args: args])
        collect(port, System.monotonic_time(:millisecond) + timeout, [], 0)
    end
  end

  @spec decode64(String.t()) :: {:ok, binary()} | {:error, :invalid_base64}
  def decode64(value) when is_binary(value) do
    case Base.decode64(value) do
      {:ok, decoded} -> {:ok, decoded}
      :error -> {:error, :invalid_base64}
    end
  end

  defp csv_cell(value) do
    text = to_string(value)

    if String.contains?(text, [",", "\"", "\n"]) do
      "\"" <> String.replace(text, "\"", "\"\"") <> "\""
    else
      text
    end
  end

  @max_port_bytes 4_194_304

  defp collect(port, deadline, acc, bytes) do
    remaining = deadline - System.monotonic_time(:millisecond)

    if remaining <= 0 do
      Port.close(port)
      {:error, :timeout}
    else
      receive do
        {^port, {:data, data}} ->
          bytes = bytes + byte_size(data)

          if bytes > @max_port_bytes do
            Port.close(port)
            {:error, :output_too_large}
          else
            collect(port, deadline, [data | acc], bytes)
          end

        {^port, {:exit_status, 0}} ->
          {:ok, acc |> Enum.reverse() |> IO.iodata_to_binary()}

        {^port, {:exit_status, status}} ->
          {:error, {:exit, status}}
      after
        remaining ->
          Port.close(port)
          {:error, :timeout}
      end
    end
  end

  @spec retry((-> term()), pos_integer(), non_neg_integer()) :: {:ok, term()} | {:error, term()}
  def retry(fun, attempts \\ 3, base_ms \\ 200)
      when is_function(fun, 0) and attempts >= 1 do
    case fun.() do
      {:ok, _} = ok ->
        ok

      {:error, _reason} = error when attempts == 1 ->
        error

      {:error, _reason} ->
        Process.sleep(base_ms)
        retry(fun, attempts - 1, base_ms * 2)

      other ->
        {:ok, other}
    end
  end
end
