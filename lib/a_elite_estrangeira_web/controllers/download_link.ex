defmodule AEliteEstrangeiraWeb.DownloadLink do
  @moduledoc false

  @mime %{
    ".json" => "application/json",
    ".html" => "text/html",
    ".pdf" => "application/pdf"
  }

  def safe_filename?(filename) when is_binary(filename) do
    String.length(filename) > 0 and
      Path.extname(filename) in Map.keys(@mime) and
      not String.contains?(filename, ["/", "\\", ".."])
  end

  def safe_filename?(_filename), do: false

  def data_uri(filename, content) do
    if safe_filename?(filename) do
      "data:#{Map.fetch!(@mime, Path.extname(filename))};base64," <> Base.encode64(content)
    end
  end
end
