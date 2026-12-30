defmodule AEliteEstrangeira.WindowsAgent do
  @moduledoc false

  @port 8742

  def home do
    System.get_env("WINDOWS_AGENT_HOME") ||
      Path.join(
        System.get_env("LOCALAPPDATA") ||
          Path.join([System.user_home!(), "AppData", "Local"]),
        "windows-agent"
      )
  end

  def token_file, do: Path.join(home(), "token")

  def ensure_token do
    File.mkdir_p!(home())

    case File.read(token_file()) do
      {:ok, token} when byte_size(token) >= 20 ->
        {:ok, :existing}

      _ ->
        token = "windows_" <> Base.url_encode64(:crypto.strong_rand_bytes(32), padding: false)
        File.write!(token_file(), token)
        {:ok, :created}
    end
  end

  def status do
    %{
      agent: "windows-agent",
      port: @port,
      home: home(),
      token_file: token_file(),
      token_present: File.exists?(token_file()),
      tools: 25
    }
  end

  def prepare do
    {:ok, token_state} = ensure_token()
    Map.put(status(), :token_state, token_state)
  end
end
