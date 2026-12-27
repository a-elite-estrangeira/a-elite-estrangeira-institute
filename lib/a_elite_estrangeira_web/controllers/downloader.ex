defmodule AEliteEstrangeiraWeb.Downloader do

  def safe_filename?(filename) when is_binary(filename) do
    String.length(filename) > 0 and String.ends_with?(filename, ".json") and
      not String.contains?(filename, ["/", "\\", ".."])
  end

  def safe_filename?(_filename), do: false

  def data_uri(filename, json) do
    if safe_filename?(filename) do
      "data:application/json;base64," <> Base.encode64(json)
    end
  end
end
