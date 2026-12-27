defmodule AEliteEstrangeira.Whatsapp.WorkspaceTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Whatsapp.Workspace

  test "overview is simulation with users channels communities groups" do
    overview = Workspace.overview()
    assert overview.mode == "simulation"
    assert overview.connected == false
    assert length(overview.users) == 3
    assert overview.channels != []
    assert overview.communities != []
    assert overview.groups != []
    refute inspect(overview) =~ ~r/\+\d{10,}/
  end

  test "toggle automation flips only the target" do
    [first | _] = Workspace.channels()
    toggled = Workspace.toggle_automation(Workspace.channels(), first.id)
    assert hd(toggled).automation == not first.automation
  end

  test "add simulated user validates name" do
    assert {:error, :empty_name} = Workspace.add_user(Workspace.users(), "  ")
    assert {:ok, users} = Workspace.add_user(Workspace.users(), "Operator Four")
    assert List.last(users).name == "Operator Four"
  end

  test "state survives save and reload from a local file with contact hashes only" do
    path =
      Path.join(
        System.tmp_dir!(),
        "elite-whatsapp-workspace-#{:erlang.unique_integer([:positive])}.json"
      )

    on_exit(fn -> File.rm(path) end)

    assert Workspace.load_state(path) == Workspace.defaults()

    {:ok, users} = Workspace.add_user(Workspace.defaults().users, "Operator Four")
    channels = Workspace.toggle_automation(Workspace.defaults().channels, "channel-alerts")

    state = %{Workspace.defaults() | users: users, channels: channels}
    assert :ok = Workspace.save_state(state, path)

    reloaded = Workspace.load_state(path)
    assert reloaded == state
    assert List.last(reloaded.users).name == "Operator Four"
    assert hd(reloaded.channels).automation == false

    raw = File.read!(path)
    refute raw =~ ~r/\+\d{10,}/
    assert Enum.all?(reloaded.users, &String.starts_with?(&1.contact_hash, "sim-"))
    refute File.exists?(path <> ".tmp")
  end

  test "corrupt or tampered state file falls back safely and never keeps a real number" do
    path =
      Path.join(
        System.tmp_dir!(),
        "elite-whatsapp-workspace-#{:erlang.unique_integer([:positive])}.json"
      )

    on_exit(fn -> File.rm(path) end)

    File.write!(path, "not json")
    assert Workspace.load_state(path) == Workspace.defaults()

    tampered =
      Jason.encode!(%{
        users: [
          %{
            id: "user-sim-9",
            name: "Operator Nine",
            role: "admin",
            status: "active",
            contact_hash: "+5511999999999",
            message_count: -3
          }
        ],
        channels: "broken"
      })

    File.write!(path, tampered)
    state = Workspace.load_state(path)

    assert [
             %{
               name: "Operator Nine",
               role: "viewer",
               contact_hash: "sim-user-sim-9",
               message_count: 0
             }
           ] =
             state.users

    assert state.channels == Workspace.defaults().channels
    refute inspect(state) =~ "5511999999999"
  end

  test "preview is simulated dispatch without source" do
    preview = Workspace.preview()
    assert preview.mode == "simulation"
    assert preview.deliveries != []
    assert preview.message =~ "Cookies: critical"
    refute preview.message =~ "History: low"
    assert preview.assessment.confidence == "low"
    assert preview.message =~ "the listed rows are a sample, not a collection"
    assert preview.message =~ "chances about even (50%"
  end
end
