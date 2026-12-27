defmodule AEliteEstrangeiraWeb.Layouts do
  @moduledoc false

  use AEliteEstrangeiraWeb, :html

  embed_templates "layouts/*"

  attr :name, :string, required: true
  attr :nonce, :string, default: nil
  attr :defer, :boolean, default: false

  def script_tag(assigns) do
    src = AEliteEstrangeiraWeb.ScriptAssets.src(assigns.name)

    assigns = assign(assigns, :src, src)

    ~H"""
    <script src={@src} nonce={@nonce} defer={@defer}>
    </script>
    """
  end
end
