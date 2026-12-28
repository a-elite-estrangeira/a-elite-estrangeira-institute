defmodule AEliteEstrangeira.DatabaseBootTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.DatabaseBoot

  setup do
    previous = System.get_env("ELITE_DATABASE_SERVICE")
    System.put_env("ELITE_DATABASE_SERVICE", "TESTPDB1")

    on_exit(fn ->
      if previous,
        do: System.put_env("ELITE_DATABASE_SERVICE", previous),
        else: System.delete_env("ELITE_DATABASE_SERVICE")
    end)

    :ok
  end

  defp start_boot(runner) do
    name = :"database_boot_#{System.unique_integer([:positive])}"
    {:ok, pid} = DatabaseBoot.start_link(name: name, runner: runner, timeout_s: 10)
    {name, pid}
  end

  defp wait_state(name, wanted, attempts \\ 50)
  defp wait_state(_name, _wanted, 0), do: raise("state never reached")

  defp wait_state(name, wanted, attempts) do
    status = DatabaseBoot.status(name)

    if status.state == wanted do
      status
    else
      Process.sleep(20)
      wait_state(name, wanted, attempts - 1)
    end
  end

  test "boot runs in background and reaches ready with measured time" do
    runner = fn "database_start", %{timeout_s: 10}, _timeout ->
      {:ok,
       %{
         "ok" => true,
         "state" => "ready",
         "already_running" => false,
         "started" => ["listener", "instance"],
         "elapsed_ms" => 72_000
       }}
    end

    {name, pid} = start_boot(runner)
    status = wait_state(name, "ready")

    assert status.configured
    assert status.attempts == 1
    assert status.already_running == false
    assert status.started_services == ["listener", "instance"]
    assert status.elapsed_ms == 72_000
    assert status.ready_at
    assert DatabaseBoot.ready?(name)
    GenServer.stop(pid)
  end

  test "already running database is declared, not restarted" do
    runner = fn "database_start", _payload, _timeout ->
      {:ok,
       %{
         "ok" => true,
         "state" => "ready",
         "already_running" => true,
         "started" => [],
         "elapsed_ms" => 370
       }}
    end

    {name, pid} = start_boot(runner)
    status = wait_state(name, "ready")

    assert status.already_running == true
    assert status.started_services == []
    GenServer.stop(pid)
  end

  test "failed boot is declared and the process stays alive degraded" do
    runner = fn "database_start", _payload, _timeout ->
      {:ok, %{"ok" => false, "state" => "failed", "error" => "service start denied"}}
    end

    {name, pid} = start_boot(runner)

    status =
      Enum.reduce_while(1..50, nil, fn _, _ ->
        current = DatabaseBoot.status(name)

        if current.error do
          {:halt, current}
        else
          Process.sleep(20)
          {:cont, current}
        end
      end)

    assert status.error == "service start denied"
    assert status.state == "starting"
    assert Process.alive?(pid)
    refute DatabaseBoot.ready?(name)
    GenServer.stop(pid)
  end

  test "registry value parses from user environment output" do
    output =
      "\r\nHKEY_CURRENT_USER\\Environment\r\n" <>
        "    ELITE_DATABASE_SERVICE    REG_SZ    TESTPDB1\r\n"

    assert DatabaseBoot.parse_registry_value(
             output,
             "ELITE_DATABASE_SERVICE"
           ) == "TESTPDB1"

    assert DatabaseBoot.parse_registry_value(output, "ELITE_DATABASE_CLIENT") ==
             nil
  end

  test "unconfigured database stays disabled without calling the operator" do
    System.delete_env("ELITE_DATABASE_SERVICE")
    runner = fn _, _, _ -> raise "must not be called" end
    name = :"database_boot_#{System.unique_integer([:positive])}"
    {:ok, pid} = DatabaseBoot.start_link(name: name, runner: runner)

    status = DatabaseBoot.status(name)
    assert status.state == "disabled"
    refute status.configured
    GenServer.stop(pid)
  end
end
