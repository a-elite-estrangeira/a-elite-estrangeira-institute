defmodule AEliteEstrangeira.AccountsTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Accounts

  setup do
    name = :"accounts_#{System.unique_integer([:positive])}"
    start_supervised!({Accounts, name: name, path: nil})
    %{server: name}
  end

  test "registers, authenticates and rejects duplicate e-mail", %{server: server} do
    params = %{
      "email" => " Client@Example.com ",
      "password" => "correct horse battery",
      "birth" => "1990-01-02"
    }

    assert {:ok, account, 0} = Accounts.register(params, server: server)
    assert account.email == "client@example.com"
    assert account.type == "personal"
    refute Map.has_key?(account, :password)
    refute Map.has_key?(account, :birth)

    assert {:error, :email_taken} = Accounts.register(params, server: server)

    assert {:ok, ^account, 0} =
             Accounts.authenticate("client@example.com", "correct horse battery", {192, 0, 2, 1},
               server: server
             )

    assert {:error, :invalid_credentials} =
             Accounts.authenticate("client@example.com", "wrong password value", {192, 0, 2, 1},
               server: server
             )
  end

  test "company account keeps company and contact, personal birth is only validated", %{
    server: server
  } do
    assert {:ok, account, 0} =
             Accounts.register(
               %{
                 "email" => "company@example.com",
                 "password" => "correct horse battery",
                 "birth" => "1980-05-06",
                 "type" => "empresa",
                 "company" => "Example Company",
                 "contact" => "Account Owner"
               },
               server: server
             )

    assert account.type == "company"
    assert account.company == "Example Company"
    assert account.contact == "Account Owner"

    assert {:error, :invalid_birth} =
             Accounts.register(
               %{
                 "email" => "bad@example.com",
                 "password" => "correct horse battery",
                 "birth" => "2999-01-01"
               },
               server: server
             )
  end

  test "child profile needs guardian consent and is idempotent by request key", %{server: server} do
    assert {:ok, guardian, 0} =
             Accounts.register(
               %{
                 "email" => "guardian@example.com",
                 "password" => "correct horse battery",
                 "birth" => "1990-01-02"
               },
               server: server
             )

    params = %{
      "requestKey" => "child-request-1",
      "name" => "Child Name",
      "birth" => "2018-03-04",
      "consent" => true
    }

    assert {:ok, child} = Accounts.create_child(guardian.id, params, server: server)
    assert {:ok, ^child} = Accounts.create_child(guardian.id, params, server: server)
    refute Map.has_key?(child, :birth)

    assert {:error, :invalid_child} =
             Accounts.create_child(guardian.id, %{params | "consent" => false}, server: server)
  end

  test "recovery code works once and increments session version", %{server: server} do
    assert {:ok, account, 0} =
             Accounts.register(
               %{
                 "email" => "recover@example.com",
                 "password" => "correct horse battery",
                 "birth" => "1990-01-02"
               },
               server: server
             )

    assert {:ok, %{code: code}} =
             Accounts.issue_recovery_code("recover@example.com", server: server)

    assert {:ok, account_id} =
             Accounts.recover("recover@example.com", code, "new correct horse battery",
               server: server
             )

    assert account_id == account.id
    assert Accounts.session_version(account.id, server: server) == 1

    assert {:error, :invalid_recovery_code} =
             Accounts.recover("recover@example.com", code, "another correct horse",
               server: server
             )

    assert {:ok, _account, 1} =
             Accounts.authenticate(
               "recover@example.com",
               "new correct horse battery",
               {192, 0, 2, 2},
               server: server
             )
  end
end
