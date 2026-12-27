defmodule AEliteEstrangeira.CareerSession do
  @profile_name "Personal"
  @locale "pt-BR"
  @states [:active, :expired, :unknown]

  def profile_name, do: @profile_name
  def locale, do: @locale
  def states, do: @states

  def classify(url, markers \\ %{})

  def classify(url, markers) when is_binary(url) and is_map(markers) do
    path =
      case URI.parse(url) do
        %URI{scheme: "https", host: "www.linkedin.com", path: path} -> path || "/"
        _ -> nil
      end

    cond do
      is_nil(path) ->
        :unknown

      sign_in_path?(path) or marker?(markers, :login_form) or marker?(markers, :checkpoint) ->
        :expired

      marker?(markers, :account_nav) ->
        :active

      true ->
        :unknown
    end
  end

  def classify(_url, _markers), do: :unknown

  def label(:active), do: "Session active"
  def label(:expired), do: "Session expired"
  def label(_state), do: "Session unknown"

  def action(:active),
    do: "Original Brave Personal profile is signed in. No credential was read or exported."

  def action(:expired),
    do: "Sign in manually in Brave Personal. Checkpoint and 2FA stay manual."

  def action(_state),
    do:
      "Import Brave Personal, then open the Personal surface. The session stays in the original profile."

  def metadata(state, checked_at) when state in @states and is_binary(checked_at) do
    %{state: state, checked_at: checked_at, profile: @profile_name, locale: @locale}
  end

  def metadata(_state, _checked_at), do: metadata(:unknown, "not checked yet")

  defp sign_in_path?(path) do
    String.starts_with?(path, "/login") or
      String.starts_with?(path, "/uas/login") or
      String.starts_with?(path, "/checkpoint") or
      String.starts_with?(path, "/authwall")
  end

  defp marker?(markers, key), do: markers[key] == true or markers[to_string(key)] == true
end
