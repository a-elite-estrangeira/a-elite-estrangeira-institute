defmodule AEliteEstrangeira.Detection.LanguageCatalog do
  @moduledoc """
  English-only language catalog for alert enrichment.

  The product ships in English only. Lookup always returns the English
  entry, regardless of the requested code, and search only matches
  English. Translation into additional languages is added in the future
  on client demand.
  """

  @english %{
    code: "en",
    name: "English",
    speakers: 0,
    status: nil,
    translated_keys: 2,
    total_keys: 2,
    tier: "safe"
  }

  def lookup(_code), do: {:ok, @english}

  def search(query, limit \\ 10)

  def search(query, limit) when is_binary(query) and is_integer(limit) do
    needle = String.downcase(query)
    limit = limit |> max(1) |> min(50)

    if String.contains?("english", needle) do
      Enum.take([%{name: "English", type: "language", code: "en", label: "English"}], limit)
    else
      []
    end
  end

  def search(_query, _limit), do: []

  def summary(code) do
    {:ok, entry} = lookup(code)

    %{
      language_code: entry.code,
      language_name: entry.name,
      language_speakers: entry.speakers,
      language_status: entry.status,
      language_tier: entry.tier,
      language_translated_keys: entry.translated_keys,
      language_total_keys: entry.total_keys
    }
  end
end
