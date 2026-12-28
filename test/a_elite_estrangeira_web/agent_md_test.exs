defmodule AEliteEstrangeiraWeb.AgentMdTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeiraWeb.AgentMd

  test "js/0 routes send to telegram_send only while the telegram target is active" do
    js = AgentMd.js()

    assert js =~ "telegramMode(t)?'telegram_send\\n':'monitor_send\\n'"
    assert js =~ "function send(e){if(cookieMode(t))return;"
  end

  test "js/0 routes typing to telegram_type only while the telegram target is active" do
    js = AgentMd.js()

    assert js =~ "telegramMode(t)?'telegram_type\\n':'monitor_type\\n'"
  end

  test "js/0 gates inbound typing by target" do
    js = AgentMd.js()

    assert js =~ "window.__askAiType=function(v){if(cookieMode(t)||telegramMode(t))return;"

    assert js =~
             "window.__askAiTelegramType=function(v){if(cookieMode(t)||!telegramMode(t))return;"
  end

  test "js/0 resolves the pending Ask AI request only for its own target" do
    js = AgentMd.js()

    assert js =~ "pendingTarget=telegramActive()?'telegram':'muse'"
    assert js =~ "resolvePending('muse',text)"
    assert js =~ "resolvePending('telegram',text)"
    assert js =~ "window.__instituteTelegramResponse=telegramResponse"
    assert js =~ "window.__telegramResponse=telegramResponse"
    assert js =~ "'__instituteMonitorResponse'"
    assert js =~ "'__museMonitorResponse'"
  end

  test "js/0 appends an unsolicited telegram output only in telegram mode" do
    js = AgentMd.js()

    assert js =~
             "if(telegramActive()&&window.__askAiAppendAssistant)window.__askAiAppendAssistant(text)"
  end
end
