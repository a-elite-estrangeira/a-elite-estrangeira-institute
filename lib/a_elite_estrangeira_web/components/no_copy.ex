defmodule AEliteEstrangeiraWeb.NoCopy do
  @moduledoc false

  use Phoenix.Component

  attr(:nonce, :string, default: nil)

  def style(assigns) do
    ~H"""
    <style id="no-copy-style" nonce={@nonce}>
      html{-webkit-user-select:none;-moz-user-select:none;user-select:none;-webkit-touch-callout:none}
      input,textarea,select,[contenteditable]{-webkit-user-select:text;-moz-user-select:text;user-select:text;-webkit-touch-callout:default}
      img,a{-webkit-user-drag:none}
    </style>
    """
  end
end
