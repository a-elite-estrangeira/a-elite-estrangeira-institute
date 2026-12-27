defmodule AEliteEstrangeira.Packet do
  @moduledoc false

  @spec ipv4_header(binary()) :: {:ok, map()} | {:error, :not_ipv4}
  def ipv4_header(
        <<version::4, ihl::4, _tos::8, total::16, _id::16, _flags::3, _frag::13, ttl::8,
          protocol::8, _checksum::16, src::32, dst::32, _rest::binary>> = packet
      )
      when version == 4 and ihl >= 5 and total >= ihl * 4 and
             byte_size(packet) >= ihl * 4 do
    {:ok,
     %{
       version: version,
       header_bytes: ihl * 4,
       total_bytes: total,
       ttl: ttl,
       protocol: protocol,
       checksum_valid: header_checksum_valid?(binary_part(packet, 0, ihl * 4)),
       source: ip(src),
       destination: ip(dst)
     }}
  end

  def ipv4_header(_other), do: {:error, :not_ipv4}

  @spec dns_name(String.t()) :: {:ok, [String.t()]} | {:error, term()}
  def dns_name(host) when is_binary(host) do
    case :inet_res.gethostbyname(String.to_charlist(host)) do
      {:ok, {:hostent, _name, _aliases, _type, _length, addresses}} ->
        {:ok, Enum.map(addresses, &:inet.ntoa/1) |> Enum.map(&to_string/1)}

      {:error, reason} ->
        {:error, reason}
    end
  end

  defp header_checksum_valid?(header) do
    sum =
      for <<word::16 <- header>>, reduce: 0 do
        acc -> acc + word
      end

    fold = fn
      value, _self when value <= 0xFFFF -> value
      value, self -> self.(rem(value, 0x10000) + div(value, 0x10000), self)
    end

    fold.(sum, fold) == 0xFFFF
  end

  defp ip(value) do
    <<a, b, c, d>> = <<value::32>>
    "#{a}.#{b}.#{c}.#{d}"
  end
end
