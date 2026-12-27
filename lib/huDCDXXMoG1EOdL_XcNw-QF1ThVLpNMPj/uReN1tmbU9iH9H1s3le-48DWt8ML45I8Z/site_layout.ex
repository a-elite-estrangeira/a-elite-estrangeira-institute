defmodule AEliteEstrangeiraWeb.SiteLayout do
  @moduledoc """
  Shared site shell extracted verbatim from the UpdateLive template.

  The header (with the profile banner), the footer and the Ask AI
  panel render the exact original markup; the page main content is
  passed as the inner block. Pricing, Sales and Enterprise keep
  their named shells until their original content exists in the
  permitted code, so they are not wrapped by this shell yet.
  """

  use AEliteEstrangeiraWeb, :html

  embed_templates "tV7twtMF2illUo7MdhK47PkUZ67mIn39L/*"

  slot :inner_block, required: true

  def site_shell(assigns) do
    ~H"""
    <div class="flex min-w-0" data-elite-layout="original">
      <div class="flex-1 min-w-0" data-elite-page-column="original">
        <.site_header />
        {render_slot(@inner_block)}
        <.site_footer />
      </div>
      <.ask_ai_panel />
    </div>
    """
  end
end
