defmodule AEliteEstrangeiraWeb.BrowserOpenerHookTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeiraWeb.BrowserOpenerHook

  @valid_intake %{
    "book" => 6,
    "totalPages" => 195,
    "pagesPerEvent" => 20,
    "totalEvents" => 10,
    "lastBlockPages" => 15,
    "censusBefore" => 129,
    "censusProjected" => 139,
    "readers" => [49, 49, 49, 48]
  }

  test "config decides book run book 6 with 20 pages per event" do
    book_run = BrowserOpenerHook.config()["bookRun"]

    assert is_map(book_run)
    assert book_run["book"] == 6
    assert book_run["pagesPerEvent"] == 20
  end

  test "validate_book_intake/2 accepts the closed book 6 intake" do
    assert BrowserOpenerHook.validate_book_intake(6, @valid_intake) == :ok
  end

  test "validate_book_intake/2 rejects readers that do not sum to total pages" do
    intake = %{@valid_intake | "readers" => [49, 49, 49, 47]}

    assert {:error, _reason} = BrowserOpenerHook.validate_book_intake(6, intake)
  end

  test "validate_book_intake/2 rejects a total events count that is not the ceiling" do
    intake = %{@valid_intake | "totalEvents" => 9, "censusProjected" => 138}

    assert {:error, _reason} = BrowserOpenerHook.validate_book_intake(6, intake)
  end

  test "validate_book_intake/2 rejects a census projection that does not close" do
    intake = %{@valid_intake | "censusProjected" => 140}

    assert {:error, _reason} = BrowserOpenerHook.validate_book_intake(6, intake)
  end

  test "validate_book_intake/2 rejects an intake for another book" do
    intake = %{@valid_intake | "book" => 5}

    assert {:error, _reason} = BrowserOpenerHook.validate_book_intake(6, intake)
  end

  test "intake_prompt/1 asks for book-6 in blocks of 20 with the intake marker" do
    prompt = BrowserOpenerHook.intake_prompt(6)

    assert prompt =~ "book-6"
    assert prompt =~ "20"
    assert prompt =~ "event-intake"
    assert prompt =~ "INTAKE_READY"
  end

  test "event_prompt/5 asks for step 1 pages 1 to 20 with the continue marker" do
    prompt = BrowserOpenerHook.event_prompt(6, 1, 10, 195, 129)

    assert prompt =~ "Step 1"
    assert prompt =~ "páginas"
    assert prompt =~ ~r/1\D+20/
    assert prompt =~ "CONTINUE"
  end

  test "js/0 carries the book run toggle, state key and intake marker" do
    js = BrowserOpenerHook.js()

    assert js =~ "data-book-run-toggle"
    assert js =~ "elite-book-run-v1"
    assert js =~ "INTAKE_READY"
  end

  test "js/0 inserts the book run toggle before the cookie toggle" do
    js = BrowserOpenerHook.js()

    assert js =~
             ~r/insertBefore\(\s*[A-Za-z_$][\w$]*[Bb]ook[\w$]*\s*,\s*[A-Za-z_$][\w$]*(?:[Cc]ookie|[Tt]oggle)[\w$]*\s*\)/
  end

  test "js/0 scopes Ask AI selectors to the panel and dedupes book toggles" do
    js = BrowserOpenerHook.js()

    assert js =~ ~s|panel.querySelectorAll("[data-book-run-toggle]")|
    assert js =~ "if (index > 0) extra.remove()"
    assert js =~ ~s|panel.querySelector("#ask-ai-question")|
    refute js =~ ~s|document.querySelector("#ask-ai-question")|
    refute js =~ ~s|document.querySelector("[data-cookie-toggle]")|
    refute js =~ ~s|document.querySelector("[data-book-run-toggle]")|
  end

  test "telegram_type_message/1 and telegram_send_message/1 frame the telegram ipc" do
    assert BrowserOpenerHook.telegram_type_message("hi") == "telegram_type\nhi"
    assert BrowserOpenerHook.telegram_send_message("hi") == "telegram_send\nhi"
  end

  test "config decides the telegram toggle titles" do
    titles = BrowserOpenerHook.config()["titles"]

    assert titles["telegram"] == "Telegram"
    assert titles["telegramOn"] == "Telegram (on)"
  end

  test "js/0 inserts the telegram toggle immediately before the cookie toggle" do
    js = BrowserOpenerHook.js()

    assert js =~ "data-telegram-toggle"
    assert js =~ "elite-telegram-mode"
    assert js =~ ~r/insertBefore\(\s*eliteTelegramToggle\s*,\s*anchor\s*\)/
    assert js =~ "eliteTelegramEnsureToggle(panel)"
  end

  test "js/0 keeps cookie, book and telegram modes exclusive" do
    js = BrowserOpenerHook.js()

    assert js =~ ~s|panel.classList.remove("elite-telegram-mode")|
    assert js =~ ~s|panel.classList.toggle("elite-telegram-mode")|
    assert js =~ ~s|panel.classList.toggle("elite-cookie-mode")|
    assert js =~ ~s|panel.classList.add("elite-book-mode")|
  end

  test "js/0 dedupes telegram toggles and scopes selectors to the panel" do
    js = BrowserOpenerHook.js()

    assert js =~ ~s|panel.querySelectorAll("[data-telegram-toggle]")|
    refute js =~ ~s|document.querySelector("[data-telegram-toggle]")|
  end

end
