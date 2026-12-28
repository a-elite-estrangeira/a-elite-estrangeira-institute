defmodule AEliteEstrangeira.Detection.CoverageCheck do
  @moduledoc false

  def collapsed?(current, median), do: median > 0 and current / median < 0.2

end
