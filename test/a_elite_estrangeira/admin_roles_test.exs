defmodule AEliteEstrangeira.AdminRolesTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.AdminRoles

  test "installer is deterministically the owner admin, exterior otherwise" do
    assert AdminRoles.deterministic_role({127, 0, 0, 1}) == "owner_admin"
    assert AdminRoles.deterministic_role({0, 0, 0, 0, 0, 0, 0, 1}) == "owner_admin"
    assert AdminRoles.deterministic_role({192, 0, 2, 10}) == "exterior"
    assert AdminRoles.deterministic_role(nil) == "exterior"
    assert AdminRoles.deterministic_role({192, 0, 2, 10}, %{id: "account"}) == "client"
  end

  test "roles separate approval, execution and audit" do
    assert AdminRoles.role_ids() == ~w(owner_admin operator analyst auditor client exterior)
    assert AdminRoles.allowed?("owner_admin", "approve_irreversible")
    assert AdminRoles.allowed?("owner_admin", "grant_roles")
    assert AdminRoles.allowed?("operator", "execute_approved")
    refute AdminRoles.allowed?("operator", "approve_irreversible")
    refute AdminRoles.allowed?("operator", "grant_roles")
    assert AdminRoles.allowed?("analyst", "recommend")
    refute AdminRoles.allowed?("analyst", "execute_approved")
    assert AdminRoles.allowed?("auditor", "view_audit")
    refute AdminRoles.allowed?("auditor", "execute_approved")
    refute AdminRoles.allowed?("auditor", "approve_irreversible")
  end

  test "client and exterior see only their declared panels" do
    assert AdminRoles.allowed?("client", "view_client_panel")
    refute AdminRoles.allowed?("client", "view_admin_panel")
    refute AdminRoles.allowed?("client", "view_audit")
    assert AdminRoles.allowed?("exterior", "view_exterior_panel")
    refute AdminRoles.allowed?("exterior", "view_admin_panel")
    refute AdminRoles.allowed?("exterior", "view_audit")
    refute AdminRoles.allowed?("unknown", "view_exterior_panel")
  end

  test "payload declares the deterministic basis and every mandate" do
    payload = AdminRoles.payload({127, 0, 0, 1})
    assert payload.current_role == "owner_admin"
    assert payload.deterministic == true
    assert payload.basis == "installer_local"
    assert payload.can_view_admin_panel == true
    assert length(payload.roles) == 6
    assert Enum.all?(payload.roles, &(byte_size(&1.mandate) > 0))
    assert payload.panels.admin.title == "Admin"
    assert payload.panels.exterior.title == "Exterior"
    assert payload.panels.client.title == "Client"
  end

  test "exterior payload is fail-closed: no roles, no admin panel" do
    for remote_ip <- [{192, 0, 2, 10}, nil] do
      payload = AdminRoles.payload(remote_ip)
      assert payload.current_role == "exterior"
      assert payload.can_view_admin_panel == false
      assert payload.roles == []
      assert payload.panels.admin == nil
      assert payload.panels.exterior.sections != []
      assert payload.panels.client.sections != []
    end
  end

  test "authenticated account is client and receives no admin content" do
    payload =
      AdminRoles.payload({192, 0, 2, 10},
        account: %{id: "a", email: "a@example.com", type: "personal"}
      )

    assert payload.current_role == "client"
    assert payload.authenticated == true
    assert payload.can_view_admin_panel == false
    assert payload.roles == []
    assert payload.panels.admin == nil
    assert inspect(payload.panels.client) =~ "Active session"
  end
end
