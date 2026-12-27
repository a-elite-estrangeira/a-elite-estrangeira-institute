defmodule AEliteEstrangeira.Detection.LanguageCatalogTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.Detection.LanguageCatalog

  test "lookup resolves any code to English" do
    assert {:ok, %{code: "en", tier: "safe", translated_keys: 2, total_keys: 2}} =
             LanguageCatalog.lookup("pt")

    assert {:ok, %{code: "en", tier: "safe", translated_keys: 2, total_keys: 2}} =
             LanguageCatalog.lookup("xx")

    assert {:ok, %{code: "en", tier: "safe", translated_keys: 2, total_keys: 2}} =
             LanguageCatalog.lookup(nil)
  end

  test "summary falls back to English" do
    assert %{language_code: "en"} = LanguageCatalog.summary("xx")
  end

  test "search finds English only with bounded limit" do
    assert [%{code: "en"}] = LanguageCatalog.search("english")
    assert [%{code: "en"}] = LanguageCatalog.search("en")
    assert [] = LanguageCatalog.search("Deutsch")
    assert length(LanguageCatalog.search("a", 500)) <= 50
    assert length(LanguageCatalog.search("a", 0)) <= 1
  end
end
