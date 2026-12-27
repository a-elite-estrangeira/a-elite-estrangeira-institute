defmodule AEliteEstrangeiraWeb.SiteController do
  use AEliteEstrangeiraWeb, :controller

  def page(conn, %{"page" => page}) do
    static = Path.join([:code.priv_dir(:a_elite_estrangeira), "static"])
    file = Path.expand(Path.join(static, page <> ".html"))

    with true <- String.valid?(page),
         true <- String.starts_with?(file, Path.expand(static) <> "/"),
         {:ok, html} <- File.read(file) do
      conn |> put_resp_content_type("text/html") |> send_resp(200, html)
    else
      _ -> send_resp(conn, 404, "Not Found")
    end
  end

  def blank(conn, _params) do
    script = AEliteEstrangeiraWeb.DragNotice.data_uri()
    nonce = conn.assigns[:csp_nonce]

    html =
      "<!DOCTYPE html><html lang=\"en\"><head><meta charset=\"utf-8\"><link rel=\"stylesheet\" href=\"/src/css/tHfDmB9dATrJZUyEB19-nh8Rz4M7vsBvV2oqBYAAcSKnuMnkpMw1SbpSVC40uq9n81TXjIyXI9uBfRiFN3RnMw.css\"><link rel=\"stylesheet\" href=\"/src/css/s2zqktoUTMZTFBPhpbYzLNy2P39jegWnQwmgjApyjmTgEbUFJyMQNqpRdojKLLS0WFAEJ7vyrNkN2vSW9E_6ww.css\"></head><body><div data-elite-original-drag-notice></div><script src=\"#{script}\" nonce=\"#{nonce}\"></script></body></html>"

    conn |> put_resp_content_type("text/html") |> send_resp(200, html)
  end

  def navigation(conn, _params), do: json(conn, %{})
  def session(conn, _params), do: json(conn, %{})
end
