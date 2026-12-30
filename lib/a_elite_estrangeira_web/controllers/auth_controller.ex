defmodule AEliteEstrangeiraWeb.AuthController do
  @moduledoc false

  use AEliteEstrangeiraWeb, :controller

  alias AEliteEstrangeira.{AccessControl, Accounts, AdminRoles}
  alias AEliteEstrangeiraWeb.AccountSession

  def login_page(conn, _params), do: account_page(conn, "login", "Entrar")
  def signup_page(conn, _params), do: account_page(conn, "signup", "Cadastrar-se")

  def session(conn, _params) do
    account = AccountSession.current_account(conn)

    conn
    |> no_store()
    |> json(%{
      authenticated: not is_nil(account),
      account: account,
      role: if(account, do: "client", else: "guest"),
      csrf: get_csrf_token()
    })
  end

  def login(conn, params) do
    identifier = string_param(params, "identifier")
    password = string_param(params, "password")

    cond do
      AccessControl.ip_banned?(conn.remote_ip) ->
        error(conn, 403, "E-mail, telefone ou senha incorretos.")

      identifier == "" or password == "" ->
        error(conn, 422, "E-mail, telefone ou senha incorretos.")

      true ->
        case Accounts.authenticate(identifier, password, conn.remote_ip) do
          {:ok, account, version} ->
            if AccessControl.account_banned?(account.id) do
              error(conn, 403, "E-mail, telefone ou senha incorretos.")
            else
              conn
              |> AccountSession.put_account(account, version)
              |> no_store()
              |> json(%{authenticated: true, account: account, redirect: destination(params)})
            end

          {:error, :locked} ->
            error(conn, 429, "Muitas tentativas. Tente novamente em alguns minutos.")

          {:error, _reason} ->
            error(conn, 401, "E-mail, telefone ou senha incorretos.")
        end
    end
  end

  def register(conn, params) do
    if AccessControl.ip_banned?(conn.remote_ip) do
      error(conn, 403, "Preencha os dados da sua conta.")
    else
      case Accounts.register(params) do
        {:ok, account, version} ->
          conn
          |> AccountSession.put_account(account, version)
          |> no_store()
          |> put_status(:created)
          |> json(%{authenticated: true, account: account, redirect: "/"})

        {:error, reason} ->
          register_error(conn, reason)
      end
    end
  end

  def child(conn, params) do
    account = AccountSession.current_account(conn)

    cond do
      AccessControl.ip_banned?(conn.remote_ip) ->
        error(conn, 403, "Confira os dados da criança e confirme a responsabilidade.")

      is_nil(account) ->
        error(conn, 401, "Entre com a conta do responsável para continuar.")

      true ->
        case Accounts.create_child(account.id, params) do
          {:ok, child} ->
            conn
            |> no_store()
            |> put_status(:created)
            |> json(%{child: child, redirect: "/"})

          {:error, :guardian_required} ->
            error(conn, 401, "Entre com a conta do responsável para continuar.")

          {:error, :storage_unavailable} ->
            error(conn, 503, "O serviço de acesso ainda não está disponível nesta página.")

          {:error, _reason} ->
            error(conn, 422, "Confira os dados da criança e confirme a responsabilidade.")
        end
    end
  end

  def logout(conn, _params) do
    conn
    |> AccountSession.drop()
    |> no_store()
    |> json(%{authenticated: false, redirect: "/"})
  end

  def recover(conn, params) do
    identifier = string_param(params, "identifier")
    token = string_param(params, "token")
    password = string_param(params, "password")

    if AccessControl.ip_banned?(conn.remote_ip) do
      error(conn, 403, "Confira o identificador, o código e a senha de 14 a 72 bytes.")
    else
      case Accounts.recover(identifier, token, password) do
        {:ok, account_id} ->
          AccessControl.revoke_account_sessions(account_id)

          conn
          |> AccountSession.drop()
          |> no_store()
          |> json(%{recovered: true})

        {:error, :invalid_password} ->
          error(conn, 422, "Confira o identificador, o código e a senha de 14 a 72 bytes.")

        {:error, :storage_unavailable} ->
          error(conn, 503, "O serviço de acesso ainda não está disponível nesta página.")

        {:error, _reason} ->
          error(conn, 422, "O código de recuperação é inválido, já foi usado ou expirou.")
      end
    end
  end

  def recovery_code(conn, params) do
    if AdminRoles.deterministic_role(conn.remote_ip) == "owner_admin" do
      case Accounts.issue_recovery_code(string_param(params, "identifier")) do
        {:ok, issued} ->
          conn |> no_store() |> put_status(:created) |> json(issued)

        {:error, :not_found} ->
          error(conn, 404, "Account not found.")

        {:error, _reason} ->
          error(conn, 503, "Recovery code unavailable.")
      end
    else
      error(conn, 403, "Recovery code unavailable.")
    end
  end

  defp account_page(conn, view, title) do
    conn
    |> no_store()
    |> assign(:page_title, title <> " | A Elite Estrangeira")
    |> render(:account,
      view: view,
      title: title,
      markup: account_markup(view),
      css: account_css()
    )
  end

  defp account_markup(view) do
    path = Application.app_dir(:a_elite_estrangeira, ["priv", "static", view <> ".html"])
    html = File.read!(path)
    [_head, rest] = String.split(html, ~s(<div class="page"), parts: 2)
    [markup, _tail] = String.split(~s(<div class="page") <> rest, "</body>", parts: 2)

    markup
    |> String.replace(~r/<script.*?<\/script>/s, "")
    |> String.trim()
  end

  defp account_css do
    path =
      Application.app_dir(:a_elite_estrangeira, ["priv", "static", "src", "css", "account.css"])

    path
    |> File.read!()
    |> String.replace(~s|html[data-theme="dark"]|, ~s|:host([data-theme="dark"])|)
    |> String.replace(~r/html\s*,\s*body\s*\{/, ":host{")
    |> String.replace(~r/(^|[\s}])body\s*\{/, "\\1:host{")
    |> String.replace(":root", ":host")
    |> Kernel.<>(".page{min-height:0;padding:48px 0}")
    |> Kernel.<>("@media(max-width:680px){.frame{min-height:0}.page{padding:24px 0}}")
  end

  defp destination(%{"destination" => "empresa"}), do: "/"
  defp destination(%{"destination" => "crianca"}), do: "/signup?tipo=crianca"
  defp destination(_params), do: "/"

  defp register_error(conn, :invalid_email),
    do: error(conn, 422, "Digite um e-mail válido.", "email")

  defp register_error(conn, :email_taken),
    do: error(conn, 409, "Este e-mail já está cadastrado.", "email")

  defp register_error(conn, :invalid_password),
    do: error(conn, 422, "Use de 14 a 72 bytes na senha.", "password")

  defp register_error(conn, :invalid_birth),
    do: error(conn, 422, "Digite uma data de nascimento válida.")

  defp register_error(conn, :invalid_company),
    do: error(conn, 422, "Confira o nome da empresa e o nome do responsável.")

  defp register_error(conn, :invalid_type),
    do:
      error(
        conn,
        422,
        "Esta opção de cadastro é inválida. Volte para escolher um tipo de conta."
      )

  defp register_error(conn, :storage_unavailable),
    do: error(conn, 503, "O serviço de acesso ainda não está disponível nesta página.")

  defp register_error(conn, _reason),
    do: error(conn, 422, "Preencha os dados da sua conta.")

  defp error(conn, status, message, field \\ nil) do
    conn
    |> no_store()
    |> put_status(status)
    |> json(%{message: message, field: field})
  end

  defp no_store(conn), do: put_resp_header(conn, "cache-control", "no-store")

  defp string_param(params, key) do
    case Map.get(params, key) do
      value when is_binary(value) -> value
      _ -> ""
    end
  end
end
