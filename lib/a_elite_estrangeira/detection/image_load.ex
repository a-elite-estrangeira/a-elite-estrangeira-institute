defmodule AEliteEstrangeira.Detection.ImageLoad do
  @moduledoc false

  @phantom ~w(fxsst.dll)
  def suspect?(%{signed: signed, path: path, name: name}) do
    not signed or name in @phantom or
      not String.contains?(String.downcase(path), "system32")
  end
end
