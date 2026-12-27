defmodule AEliteEstrangeiraWeb.Layouts do
  @moduledoc false

  use AEliteEstrangeiraWeb, :html

  embed_templates "GGkqifOXeYEaN4AVczaTA6j80oaeotBI4/*"

  attr :name, :string, required: true
  attr :nonce, :string, default: nil
  attr :defer, :boolean, default: false

  @doc """
  Renders a site script from its intention (the script name) with the
  request CSP nonce. The server resolves the ready URL.
  """
  def script_tag(assigns) do
    src = AEliteEstrangeiraWeb.ScriptAssets.src(assigns.name)

    assigns = assign(assigns, :src, src)

    ~H"""
    <script src={@src} nonce={@nonce} defer={@defer}>
    </script>
    """
  end
end
