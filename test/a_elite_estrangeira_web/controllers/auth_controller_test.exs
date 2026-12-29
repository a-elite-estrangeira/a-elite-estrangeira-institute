defmodule AEliteEstrangeiraWeb.AuthControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  defp unique_email do
    "client-#{System.unique_integer([:positive])}@example.com"
  end

  test "clean account pages live inside the official shell", %{conn: conn} do
    login = get(conn, "/login")
    body = html_response(login, 200)
    assert body =~ "Entrar"
    assert body =~ ~s|data-layout="original"|
    assert body =~ ~s|data-account-mount="login"|
    assert body =~ ~s|shadowrootmode="open"|
    assert body =~ "Use sua conta da A Elite Estrangeira"
    assert body =~ "data-account-form"
    assert body =~ ~s|<div class="page" data-account="login">|
    refute body =~ ~s|href="/login.html"|
    assert body =~ "Products"
    assert body =~ "Ask AI"
    assert body =~ ~s|aria-label="Supplementary navigation of A Elite Estrangeira"|

    signup = get(build_conn(), "/signup")
    body = html_response(signup, 200)
    assert body =~ "Cadastrar-se"
    assert body =~ ~s|data-layout="original"|
    assert body =~ ~s|data-account-mount="signup"|
    assert body =~ ~s|shadowrootmode="open"|
    assert body =~ ~s|<div class="page" data-account="signup">|
    refute body =~ ~s|href="/signup.html"|
  end

  test "register, session, client panel, child, logout and login", %{conn: conn} do
    email = unique_email()
    password = "correct horse battery"

    session = get(conn, "/auth/session")
    assert %{"authenticated" => false, "csrf" => csrf} = json_response(session, 200)
    assert is_binary(csrf) and csrf != ""

    registered =
      conn
      |> recycle()
      |> post("/auth/register", %{
        "email" => email,
        "password" => password,
        "birth" => "1990-01-02"
      })

    assert %{"authenticated" => true, "redirect" => "/", "account" => %{"email" => ^email}} =
             json_response(registered, 201)

    active = registered |> recycle() |> get("/auth/session")
    assert %{"authenticated" => true, "role" => "client"} = json_response(active, 200)

    panel =
      active
      |> recycle()
      |> Map.put(:remote_ip, {192, 0, 2, 10})
      |> get("/api/v1/admin-roles")

    body = json_response(panel, 200)
    assert body["current_role"] == "client"
    assert body["panels"]["admin"] == nil
    assert body["panels"]["client"]["title"] == "Client"

    child_params = %{
      "requestKey" => "child-#{System.unique_integer([:positive])}",
      "name" => "Child Name",
      "birth" => "2018-03-04",
      "consent" => true
    }

    child = active |> recycle() |> post("/auth/child", child_params)
    assert %{"child" => %{"id" => child_id}, "redirect" => "/"} = json_response(child, 201)

    child_again = child |> recycle() |> post("/auth/child", child_params)
    assert %{"child" => %{"id" => ^child_id}} = json_response(child_again, 201)

    logged_out = child_again |> recycle() |> post("/auth/logout", %{})
    assert %{"authenticated" => false, "redirect" => "/"} = json_response(logged_out, 200)

    inactive = logged_out |> recycle() |> get("/auth/session")
    assert %{"authenticated" => false} = json_response(inactive, 200)

    wrong =
      inactive
      |> recycle()
      |> post("/auth/login", %{"identifier" => email, "password" => "wrong password value"})

    assert %{"message" => "E-mail, telefone ou senha incorretos."} = json_response(wrong, 401)

    logged_in =
      wrong
      |> recycle()
      |> post("/auth/login", %{"identifier" => email, "password" => password})

    assert %{"authenticated" => true, "redirect" => "/"} = json_response(logged_in, 200)
  end

  test "duplicate e-mail returns the field message the account page translates", %{conn: conn} do
    email = unique_email()
    params = %{"email" => email, "password" => "correct horse battery", "birth" => "1990-01-02"}

    assert json_response(post(conn, "/auth/register", params), 201)

    duplicate = post(build_conn(), "/auth/register", params)

    assert %{"field" => "email", "message" => "Este e-mail já está cadastrado."} =
             json_response(duplicate, 409)
  end

  test "recovery code is owner-local, works once and revokes the old session", %{conn: conn} do
    email = unique_email()
    password = "correct horse battery"

    registered =
      post(conn, "/auth/register", %{
        "email" => email,
        "password" => password,
        "birth" => "1990-01-02"
      })

    assert json_response(registered, 201)

    exterior =
      build_conn()
      |> Map.put(:remote_ip, {192, 0, 2, 10})
      |> post("/auth/recovery-codes", %{"identifier" => email})

    assert json_response(exterior, 403)

    issued =
      build_conn()
      |> Map.put(:remote_ip, {127, 0, 0, 1})
      |> post("/auth/recovery-codes", %{"identifier" => email})

    assert %{"code" => code, "expires_at" => expires_at} = json_response(issued, 201)
    assert is_binary(expires_at)

    recovered =
      post(build_conn(), "/auth/recover", %{
        "identifier" => email,
        "token" => code,
        "password" => "new correct horse battery"
      })

    assert %{"recovered" => true} = json_response(recovered, 200)

    old_session = registered |> recycle() |> get("/auth/session")
    assert %{"authenticated" => false} = json_response(old_session, 200)

    reused =
      post(build_conn(), "/auth/recover", %{
        "identifier" => email,
        "token" => code,
        "password" => "another correct horse"
      })

    assert json_response(reused, 422)
  end
end
