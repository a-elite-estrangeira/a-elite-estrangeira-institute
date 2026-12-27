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
