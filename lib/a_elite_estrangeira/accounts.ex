defmodule AEliteEstrangeira.Accounts do
  @moduledoc false

  use GenServer

  @default_iterations 600_000
  @recovery_ttl_seconds 30 * 60
  @max_failed_logins 5
  @login_lock_seconds 15 * 60

  def start_link(opts \\ []) do
    GenServer.start_link(__MODULE__, opts, name: Keyword.get(opts, :name, __MODULE__))
  end

  def register(params, opts \\ []) when is_map(params) do
    with {:ok, account} <- build_account(params) do
      GenServer.call(server(opts), {:register, account})
    end
  end

  def authenticate(identifier, password, remote_ip, opts \\ [])
      when is_binary(identifier) and is_binary(password) do
    email = normalize_email(identifier)
    attempt_key = attempt_key(email, remote_ip)

    with :ok <- GenServer.call(server(opts), {:login_allowed, attempt_key}),
         {:ok, account} <- GenServer.call(server(opts), {:account_by_email, email}) do
      if verify_password(password, account["password"]) do
        GenServer.call(server(opts), {:login_succeeded, attempt_key})
        {:ok, public_account(account), account["session_version"] || 0}
      else
        GenServer.call(server(opts), {:login_failed, attempt_key})
        {:error, :invalid_credentials}
      end
    else
      {:error, :locked} ->
        {:error, :locked}

      {:error, :not_found} ->
        dummy_verify(password)
        GenServer.call(server(opts), {:login_failed, attempt_key})
        {:error, :invalid_credentials}
    end
  end

  def get_public(id, opts \\ [])
  def get_public(id, opts) when is_binary(id), do: GenServer.call(server(opts), {:get_public, id})
  def get_public(_id, _opts), do: nil

  def session_version(id, opts \\ [])

  def session_version(id, opts) when is_binary(id),
    do: GenServer.call(server(opts), {:session_version, id})

  def session_version(_id, _opts), do: nil

  def create_child(guardian_id, params, opts \\ [])
      when is_binary(guardian_id) and is_map(params) do
    with {:ok, child} <- build_child(guardian_id, params) do
      GenServer.call(server(opts), {:create_child, child})
    end
  end

  def issue_recovery_code(identifier, opts \\ []) when is_binary(identifier) do
    code = recovery_code()
    token_hash = hash_token(code)
    expires_at = DateTime.add(DateTime.utc_now(), @recovery_ttl_seconds, :second)

    case GenServer.call(
           server(opts),
           {:issue_recovery_code, normalize_email(identifier), token_hash, expires_at}
         ) do
      :ok -> {:ok, %{code: code, expires_at: DateTime.to_iso8601(expires_at)}}
      error -> error
    end
  end

  def recover(identifier, token, password, opts \\ [])
      when is_binary(identifier) and is_binary(token) and is_binary(password) do
    cond do
      not valid_password?(password) ->
        {:error, :invalid_password}

      String.trim(token) == "" ->
        {:error, :invalid_recovery_code}

      true ->
        password_hash = hash_password(password)

        GenServer.call(
          server(opts),
          {:recover, normalize_email(identifier), hash_token(token), password_hash}
        )
    end
  end

  def state_path do
    case Application.fetch_env(:a_elite_estrangeira, :accounts_state_path) do
      {:ok, path} ->
        path

      :error ->
        System.get_env("ACCOUNTS_STATE_PATH") ||
          Application.app_dir(:a_elite_estrangeira, ["priv", "local", "accounts.json"])
    end
  end

  @impl true
  def init(opts) do
    path = Keyword.get(opts, :path, state_path())
    {:ok, load_state(path)}
  end

  @impl true
  def handle_call({:register, account}, _from, state) do
    cond do
      state.load_error ->
        {:reply, {:error, :storage_unavailable}, state}

      Enum.any?(state.accounts, fn {_id, existing} -> existing["email"] == account["email"] end) ->
        {:reply, {:error, :email_taken}, state}

      true ->
        next = put_in(state, [:accounts, account["id"]], account)

        case persist(next) do
          :ok -> {:reply, {:ok, public_account(account), 0}, next}
          {:error, _reason} -> {:reply, {:error, :storage_unavailable}, state}
        end
    end
  end

  def handle_call({:account_by_email, email}, _from, state) do
    account =
      Enum.find_value(state.accounts, fn {_id, account} ->
        if account["email"] == email, do: account
      end)

    {:reply, if(account, do: {:ok, account}, else: {:error, :not_found}), state}
  end

  def handle_call({:get_public, id}, _from, state) do
    account = Map.get(state.accounts, id)
    {:reply, if(account, do: public_account(account)), state}
  end

  def handle_call({:session_version, id}, _from, state) do
    account = Map.get(state.accounts, id)
    {:reply, account && (account["session_version"] || 0), state}
  end

  def handle_call({:login_allowed, key}, _from, state) do
    now = System.system_time(:second)
    attempt = Map.get(state.attempts, key, %{})

    if (attempt[:locked_until] || 0) > now do
      {:reply, {:error, :locked}, state}
    else
      {:reply, :ok, state}
    end
  end

  def handle_call({:login_failed, key}, _from, state) do
    now = System.system_time(:second)
    attempt = Map.get(state.attempts, key, %{count: 0, locked_until: 0})
    count = if attempt.locked_until > now, do: attempt.count, else: attempt.count + 1

    locked_until =
      if count >= @max_failed_logins, do: now + @login_lock_seconds, else: attempt.locked_until

    attempts = Map.put(state.attempts, key, %{count: count, locked_until: locked_until})
    {:reply, :ok, %{state | attempts: attempts}}
  end

  def handle_call({:login_succeeded, key}, _from, state) do
    {:reply, :ok, %{state | attempts: Map.delete(state.attempts, key)}}
  end

  def handle_call({:create_child, child}, _from, state) do
    existing = Map.get(state.children, child["request_key"])

    cond do
      state.load_error ->
        {:reply, {:error, :storage_unavailable}, state}

      not Map.has_key?(state.accounts, child["guardian_id"]) ->
        {:reply, {:error, :guardian_required}, state}

      existing && existing["guardian_id"] == child["guardian_id"] ->
        {:reply, {:ok, public_child(existing)}, state}

      existing ->
        {:reply, {:error, :invalid_child}, state}

      true ->
        next = put_in(state, [:children, child["request_key"]], child)

        case persist(next) do
          :ok -> {:reply, {:ok, public_child(child)}, next}
          {:error, _reason} -> {:reply, {:error, :storage_unavailable}, state}
        end
    end
  end

  def handle_call({:issue_recovery_code, email, token_hash, expires_at}, _from, state) do
    account =
      Enum.find_value(state.accounts, fn {_id, account} ->
        if account["email"] == email, do: account
      end)

    cond do
      state.load_error ->
        {:reply, {:error, :storage_unavailable}, state}

      is_nil(account) ->
        {:reply, {:error, :not_found}, state}

      true ->
        recovery =
          state.recovery
          |> Enum.reject(fn {_hash, entry} -> entry["account_id"] == account["id"] end)
          |> Map.new()
          |> Map.put(token_hash, %{
            "account_id" => account["id"],
            "expires_at" => DateTime.to_iso8601(expires_at)
          })

        next = %{state | recovery: recovery}

        case persist(next) do
          :ok -> {:reply, :ok, next}
          {:error, _reason} -> {:reply, {:error, :storage_unavailable}, state}
        end
    end
  end

  def handle_call({:recover, email, token_hash, password_hash}, _from, state) do
    entry = Map.get(state.recovery, token_hash)
    account = entry && Map.get(state.accounts, entry["account_id"])

    cond do
      state.load_error ->
        {:reply, {:error, :storage_unavailable}, state}

      is_nil(entry) or is_nil(account) or account["email"] != email or
          recovery_expired?(entry) ->
        {:reply, {:error, :invalid_recovery_code}, state}

      true ->
        updated =
          account
          |> Map.put("password", password_hash)
          |> Map.put("session_version", (account["session_version"] || 0) + 1)

        next = %{
          state
          | accounts: Map.put(state.accounts, account["id"], updated),
            recovery: Map.delete(state.recovery, token_hash)
        }

        case persist(next) do
          :ok -> {:reply, {:ok, account["id"]}, next}
          {:error, _reason} -> {:reply, {:error, :storage_unavailable}, state}
        end
    end
  end

  defp server(opts), do: Keyword.get(opts, :server, __MODULE__)

  defp build_account(params) do
    email = normalize_email(params["email"])
    password = params["password"]
    type = normalize_type(params["type"])
    company = clean_text(params["company"], 120)
    contact = clean_text(params["contact"], 160)

    cond do
      not valid_email?(email) ->
        {:error, :invalid_email}

      not is_binary(password) or not valid_password?(password) ->
        {:error, :invalid_password}

      not valid_birth?(params["birth"]) ->
        {:error, :invalid_birth}

      type == :invalid ->
        {:error, :invalid_type}

      type == "company" and (company == "" or contact == "") ->
        {:error, :invalid_company}

      true ->
        account = %{
          "id" => random_id(),
          "email" => email,
          "type" => type,
          "password" => hash_password(password),
          "session_version" => 0,
          "created_at" => DateTime.utc_now() |> DateTime.to_iso8601()
        }

        account =
          if type == "company" do
            account |> Map.put("company", company) |> Map.put("contact", contact)
          else
            account
          end

        {:ok, account}
    end
  end

  defp build_child(guardian_id, params) do
    request_key = clean_text(params["requestKey"], 80)
    name = clean_text(params["name"], 160)

    cond do
      request_key == "" or name == "" ->
        {:error, :invalid_child}

      params["consent"] != true ->
        {:error, :invalid_child}

      not valid_birth?(params["birth"]) ->
        {:error, :invalid_child}

      true ->
        {:ok,
         %{
           "id" => random_id(),
           "request_key" => request_key,
           "guardian_id" => guardian_id,
           "name" => name,
           "consent" => true,
           "created_at" => DateTime.utc_now() |> DateTime.to_iso8601()
         }}
    end
  end

  defp load_state(path) do
    base = %{
      path: path,
      accounts: %{},
      children: %{},
      recovery: %{},
      attempts: %{},
      load_error: false
    }

    cond do
      is_nil(path) ->
        base

      not File.exists?(path) ->
        base

      true ->
        with {:ok, raw} <- File.read(path),
             {:ok, decoded} when is_map(decoded) <- Jason.decode(raw) do
          %{
            base
            | accounts: map_or_empty(decoded["accounts"]),
              children: map_or_empty(decoded["children"]),
              recovery: map_or_empty(decoded["recovery"])
          }
        else
          _ -> %{base | load_error: true}
        end
    end
  end

  defp persist(%{path: nil}), do: :ok

  defp persist(state) do
    payload =
      Jason.encode!(%{
        accounts: state.accounts,
        children: state.children,
        recovery: state.recovery
      })

    tmp = state.path <> ".tmp-#{:erlang.unique_integer([:positive])}"

    with :ok <- File.mkdir_p(Path.dirname(state.path)),
         :ok <- File.write(tmp, payload),
         :ok <- File.chmod(tmp, 0o600),
         :ok <- File.rename(tmp, state.path) do
      :ok
    else
      {:error, reason} ->
        File.rm(tmp)
        {:error, reason}
    end
  end

  defp public_account(account) do
    %{
      id: account["id"],
      email: account["email"],
      type: account["type"],
      company: account["company"],
      contact: account["contact"]
    }
  end

  defp public_child(child) do
    %{id: child["id"], guardian_id: child["guardian_id"], name: child["name"]}
  end

  defp normalize_email(value) when is_binary(value),
    do: value |> String.trim() |> String.downcase()

  defp normalize_email(_value), do: ""

  defp valid_email?(email) do
    byte_size(email) <= 254 and
      Regex.match?(~r/^[^\s@]+@[^\s@]+\.[^\s@]+$/, email)
  end

  defp valid_password?(password) when is_binary(password) do
    size = byte_size(password)
    size >= 14 and size <= 72
  end

  defp valid_password?(_password), do: false

  defp valid_birth?(value) when is_binary(value) do
    case Date.from_iso8601(value) do
      {:ok, date} -> date.year >= 1900 and Date.compare(date, Date.utc_today()) != :gt
      _ -> false
    end
  end

  defp valid_birth?(_value), do: false

  defp normalize_type(nil), do: "personal"
  defp normalize_type(""), do: "personal"
  defp normalize_type("personal"), do: "personal"
  defp normalize_type("pessoal"), do: "personal"
  defp normalize_type("empresa"), do: "company"
  defp normalize_type("company"), do: "company"
  defp normalize_type(_type), do: :invalid

  defp clean_text(value, max) when is_binary(value),
    do: value |> String.trim() |> String.slice(0, max)

  defp clean_text(_value, _max), do: ""

  defp hash_password(password) do
    iterations =
      Application.get_env(
        :a_elite_estrangeira,
        :accounts_password_iterations,
        @default_iterations
      )

    salt = :crypto.strong_rand_bytes(16)
    hash = :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, 32)

    %{
      "algorithm" => "pbkdf2_hmac_sha256",
      "iterations" => iterations,
      "salt" => Base.encode64(salt),
      "hash" => Base.encode64(hash)
    }
  end

  defp verify_password(password, %{
         "algorithm" => "pbkdf2_hmac_sha256",
         "iterations" => iterations,
         "salt" => salt64,
         "hash" => hash64
       })
       when is_integer(iterations) and iterations > 0 do
    with {:ok, salt} <- Base.decode64(salt64),
         {:ok, expected} <- Base.decode64(hash64) do
      actual = :crypto.pbkdf2_hmac(:sha256, password, salt, iterations, byte_size(expected))
      Plug.Crypto.secure_compare(actual, expected)
    else
      _ -> false
    end
  end

  defp verify_password(_password, _stored), do: false

  defp dummy_verify(password) do
    iterations =
      Application.get_env(
        :a_elite_estrangeira,
        :accounts_password_iterations,
        @default_iterations
      )

    _ = :crypto.pbkdf2_hmac(:sha256, password, "local-account-dummy-salt", iterations, 32)
    :ok
  end

  defp attempt_key(email, remote_ip) do
    :crypto.hash(:sha256, email <> "|" <> inspect(remote_ip)) |> Base.encode16(case: :lower)
  end

  defp random_id do
    18 |> :crypto.strong_rand_bytes() |> Base.url_encode64(padding: false)
  end

  defp recovery_code do
    12
    |> :crypto.strong_rand_bytes()
    |> Base.encode32(padding: false)
    |> binary_part(0, 16)
    |> String.replace(~r/(.{4})(?=.)/, "\\1-")
  end

  defp hash_token(token) do
    normalized = token |> String.trim() |> String.upcase() |> String.replace("-", "")
    :crypto.hash(:sha256, normalized) |> Base.encode16(case: :lower)
  end

  defp recovery_expired?(entry) do
    case DateTime.from_iso8601(entry["expires_at"] || "") do
      {:ok, expires_at, _offset} -> DateTime.compare(expires_at, DateTime.utc_now()) != :gt
      _ -> true
    end
  end

  defp map_or_empty(value) when is_map(value), do: value
  defp map_or_empty(_value), do: %{}
end
