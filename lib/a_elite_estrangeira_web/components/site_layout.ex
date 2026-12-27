defmodule AEliteEstrangeiraWeb.SiteLayout do

  use AEliteEstrangeiraWeb, :html

  embed_templates "site_layout/*"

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
