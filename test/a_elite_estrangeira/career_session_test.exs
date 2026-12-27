defmodule AEliteEstrangeira.CareerSessionTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.CareerSession

  test "classifies an account navigation marker as active" do
    assert CareerSession.classify("https://www.linkedin.com/feed/", %{account_nav: true}) ==
             :active
  end

  test "classifies login, checkpoint and authwall surfaces as expired" do
    for url <- [
          "https://www.linkedin.com/login/",
          "https://www.linkedin.com/uas/login",
          "https://www.linkedin.com/checkpoint/challenge",
          "https://www.linkedin.com/authwall"
        ] do
      assert CareerSession.classify(url, %{account_nav: true}) == :expired
    end

    assert CareerSession.classify("https://www.linkedin.com/feed/", %{"login_form" => true}) ==
             :expired

    assert CareerSession.classify("https://www.linkedin.com/feed/", %{checkpoint: true}) ==
             :expired
  end

  test "unknown surfaces and origins never claim a session" do
    assert CareerSession.classify("https://www.linkedin.com/feed/") == :unknown
    assert CareerSession.classify("https://example.com/feed/", %{account_nav: true}) == :unknown
    assert CareerSession.classify(nil, %{account_nav: true}) == :unknown
  end

  test "metadata carries state only, never credential material" do
    metadata = CareerSession.metadata(:active, "2026-12-27T10:54:40-03:00")

    assert metadata == %{
             state: :active,
             checked_at: "2026-12-27T10:54:40-03:00",
             profile: "Personal",
             locale: "pt-BR"
           }

    refute Map.has_key?(metadata, :cookie)
    refute Map.has_key?(metadata, :token)
    assert CareerSession.metadata(:invalid, nil).state == :unknown
  end

  test "expired action requires manual sign-in and keeps checkpoint manual" do
    assert CareerSession.action(:expired) =~ "Sign in manually"
    assert CareerSession.action(:expired) =~ "Checkpoint and 2FA stay manual"
  end
end
