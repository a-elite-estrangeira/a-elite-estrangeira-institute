defmodule AEliteEstrangeira.WindowsAgentTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.WindowsAgent

  test "prepare creates the token once in the agent home" do
    home = Path.join(System.tmp_dir!(), "windows-agent-test-#{System.unique_integer([:positive])}")
    System.put_env("WINDOWS_AGENT_HOME", home)
    on_exit(fn -> System.delete_env("WINDOWS_AGENT_HOME"); File.rm_rf!(home) end)

    assert %{token_state: :created, token_present: true, port: 8742, tools: 25} =
             WindowsAgent.prepare()

    assert %{token_state: :existing} = WindowsAgent.prepare()
    assert File.read!(WindowsAgent.token_file()) =~ ~r/^windows_/
  end
end
