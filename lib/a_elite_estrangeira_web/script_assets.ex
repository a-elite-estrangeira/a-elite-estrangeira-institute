defmodule AEliteEstrangeiraWeb.ScriptAssets do
  @moduledoc false

  def src("app.js"), do: app_path()

  def src(name) when is_binary(name) do
    raise ArgumentError, "unknown script intention: #{inspect(name)}"
  end

  def app_path do
    "/assets/js/app.js?vsn=" <> digest()
  end

  defp digest do
    path = script_path()

    with {:ok, %{mtime: mtime, size: size}} <- File.stat(path),
         key = {__MODULE__, :digest, mtime, size},
         nil <- :persistent_term.get(key, nil),
         {:ok, content} <- File.read(path) do
      digest =
        :crypto.hash(:sha256, content)
        |> Base.encode16(case: :lower)
        |> binary_part(0, 32)

      :persistent_term.put(key, digest)
      digest
    else
      digest when is_binary(digest) -> digest
      _ -> "0"
    end
  end

  defp script_path do
    priv = :code.priv_dir(:a_elite_estrangeira)

    candidates = [
      Path.join([priv, "static", "assets", "js", "app.js"]),
      Path.join([
        "assets",
        "js",
        "app.js"
      ])
    ]

    Enum.find(candidates, &File.exists?/1) || hd(candidates)
  end
end
