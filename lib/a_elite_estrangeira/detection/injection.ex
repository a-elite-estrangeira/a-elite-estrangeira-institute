defmodule AEliteEstrangeira.Detection.Injection do
  @moduledoc false

  @targets ~w(lsass.exe csrss.exe winlogon.exe services.exe)
  def score(%{dst: dst, src_path: path, access: access}) do
    (if dst in @targets, do: 50, else: 0) +
    (if String.contains?(String.downcase(path), "temp"), do: 30, else: 0) +
    (if access == :all, do: 20, else: 0)
  end
end
