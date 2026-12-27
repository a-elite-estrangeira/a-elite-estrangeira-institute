defmodule AEliteEstrangeira.Evidence do
  @moduledoc false

  @spec stamp(String.t(), binary()) :: map()
  def stamp(source, payload) when is_binary(source) and is_binary(payload) do
    %{
      source: source,
      collected_at: DateTime.utc_now() |> DateTime.to_iso8601(),
      sha256: :crypto.hash(:sha256, payload) |> Base.encode16(case: :lower),
      bytes: byte_size(payload)
    }
  end

  @spec verify(map(), binary()) :: {:ok, boolean()} | {:error, :invalid_evidence}
  def verify(%{sha256: expected}, payload) when is_binary(payload) do
    actual = :crypto.hash(:sha256, payload) |> Base.encode16(case: :lower)
    {:ok, actual == expected}
  end

  def verify(_evidence, _payload), do: {:error, :invalid_evidence}

  @spec transfer(map(), binary(), binary()) :: map() | {:error, :invalid_evidence}
  def transfer(%{sha256: sha256} = evidence, from, to)
      when is_binary(sha256) and is_binary(from) and from != "" and is_binary(to) and to != "" do
    custody = Map.get(evidence, :custody, [])
    prev = custody |> List.last(%{}) |> Map.get(:hash, sha256)
    at = DateTime.utc_now() |> DateTime.to_iso8601()

    entry = %{
      from: from,
      to: to,
      at: at,
      prev: prev,
      hash: custody_hash(sha256, prev, from, to, at)
    }

    Map.put(evidence, :custody, custody ++ [entry])
  end

  def transfer(_evidence, _from, _to), do: {:error, :invalid_evidence}

  @spec custody_valid?(map()) :: boolean()
  def custody_valid?(%{sha256: sha256, custody: custody})
      when is_binary(sha256) and is_list(custody) do
    custody
    |> Enum.reduce_while({sha256, nil, ""}, fn
      %{from: from, to: to, at: at, prev: prev, hash: hash}, {expected_prev, holder, last_at}
      when is_binary(from) and is_binary(to) and is_binary(at) ->
        if prev == expected_prev and (is_nil(holder) or from == holder) and at >= last_at and
             hash == custody_hash(sha256, prev, from, to, at) do
          {:cont, {hash, to, at}}
        else
          {:halt, :invalid}
        end

      _entry, _acc ->
        {:halt, :invalid}
    end)
    |> Kernel.!=(:invalid)
  end

  def custody_valid?(_evidence), do: false

  defp custody_hash(sha256, prev, from, to, at) do
    :crypto.hash(:sha256, Enum.join([sha256, prev, from, to, at], "\n"))
    |> Base.encode16(case: :lower)
  end

  @spec timeline([map()]) :: [map()]
  def timeline(events) when is_list(events) do
    events
    |> Enum.filter(&valid_event?/1)
    |> Enum.sort_by(& &1.collected_at)
  end

  @spec window([map()], String.t(), String.t()) :: [map()]
  def window(events, from, to)
      when is_list(events) and is_binary(from) and is_binary(to) do
    events
    |> timeline()
    |> Enum.filter(&(&1.collected_at >= from and &1.collected_at <= to))
  end

  defp valid_event?(%{collected_at: at}) when is_binary(at), do: true
  defp valid_event?(_event), do: false
end
