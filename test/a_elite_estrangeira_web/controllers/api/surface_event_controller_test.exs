defmodule AEliteEstrangeiraWeb.Api.SurfaceEventControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  test "rejects steps outside the surface allowlist", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "shell", "command" => "whoami"}]
      })

    assert %{"ok" => false, "error" => "surface action not allowed"} =
             json_response(conn, 422)
  end

  test "rejects path traversal in rename names", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [
          %{"action" => "open_folder", "folder" => "Downloads"},
          %{"action" => "rename", "from" => "../secret.txt", "to" => "x.txt"}
        ]
      })

    assert %{"ok" => false, "error" => error} = json_response(conn, 422)
    assert error =~ "not allowed"
  end

  test "rejects folders outside the allowlist", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "open_folder", "folder" => "System32"}]
      })

    assert %{"ok" => false} = json_response(conn, 422)
  end

  test "resume mission steps select then drop each variant", %{conn: conn} do
    dir =
      Path.join(
        System.tmp_dir!(),
        "surface-resume-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(dir)
    Application.put_env(:a_elite_estrangeira, :career_resume_dir, dir)
    tool = Path.join(dir, "fake-cdp.py")

    File.write!(tool, """
    import base64, json, sys
    assert sys.argv[1] == "resume_swap"
    payload = json.loads(base64.b64decode(sys.argv[2]))
    assert payload["method"] == "drop"
    name = payload["files"][0].split("/")[-1]
    print(json.dumps({"ok": True, "route": "external", "rings": [{"method": "drag-and-drop", "elapsed_ms": 5, "recoveries": 0}], "attached": name}))
    """)

    previous = System.get_env("OPERATOR_TOOL")
    System.put_env("OPERATOR_TOOL", tool)

    on_exit(fn ->
      Application.delete_env(:a_elite_estrangeira, :career_resume_dir)
      File.rm_rf(dir)

      if previous,
        do: System.put_env("OPERATOR_TOOL", previous),
        else: System.delete_env("OPERATOR_TOOL")
    end)

    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [
          %{"action" => "select_resume", "variant" => "full"},
          %{"action" => "drop_resume", "variant" => "full"},
          %{"action" => "select_resume", "variant" => "lean"},
          %{"action" => "drop_resume", "variant" => "lean"}
        ]
      })

    body = json_response(conn, 200)
    assert body["ok"] == true
    assert length(body["steps"]) == 4
    assert Enum.all?(body["steps"], & &1["ok"])
    assert body["steps"] |> Enum.at(1) |> Map.get("detail") =~ "drag-and-drop"
  end

  test "rejects resume variants outside the allowlist", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "drop_resume", "variant" => "secret"}]
      })

    assert %{"ok" => false} = json_response(conn, 422)
  end

  test "job mission steps configure, search, collect and apply in rings",
       %{conn: conn} do
    dir =
      Path.join(
        System.tmp_dir!(),
        "surface-jobs-#{System.unique_integer([:positive])}"
      )

    File.mkdir_p!(dir)
    tool = Path.join(dir, "fake-job-cdp.py")

    File.write!(tool, """
    import base64, json, sys
    assert sys.argv[1] == "job_search"
    payload = json.loads(base64.b64decode(sys.argv[2]))
    phase = payload["phase"]
    assert payload["filters"]["easy_apply"] is True
    if phase == "configure_filters":
        result = {"ok": True, "rings": [{"ring": "configure_filters",
          "applied": [{"filter": "remote"}], "missing": [],
          "modal_open": True}]}
    elif phase == "search":
        result = {"ok": True, "rings": [{"ring": "search",
          "results_count": 22, "cards_visible": 4}]}
    elif phase == "collect":
        result = {"ok": True, "count": 2, "jobs": [
          {"title": "Senior Elixir Engineer"},
          {"title": "Backend Engineer (Elixir)"}],
          "rings": [{"ring": "collect", "count": 2}]}
    else:
        assert phase == "apply"
        assert payload["apply"] is True
        assert payload["max_applications"] == 10
        result = {"ok": True, "sent_count": 1, "applications": [
          {"title": "Senior Elixir Engineer", "company": "BairesDev",
           "status": "sent", "verified": True},
          {"title": "Elixir Engineer", "company": "Gamma",
           "status": "blocked_question", "verified": False}],
          "rings": [{"ring": "apply", "status": "sent"}]}
    print(json.dumps(result))
    """)

    previous = System.get_env("OPERATOR_TOOL")
    System.put_env("OPERATOR_TOOL", tool)

    on_exit(fn ->
      File.rm_rf(dir)

      if previous,
        do: System.put_env("OPERATOR_TOOL", previous),
        else: System.delete_env("OPERATOR_TOOL")
    end)

    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [
          %{"action" => "configure_job_filters"},
          %{"action" => "search_jobs"},
          %{"action" => "collect_jobs"},
          %{"action" => "apply_jobs"}
        ]
      })

    body = json_response(conn, 200)
    assert body["ok"] == true
    assert length(body["steps"]) == 4
    assert Enum.all?(body["steps"], & &1["ok"])
    assert Enum.at(body["steps"], 0)["detail"] =~ "1 applied"
    assert Enum.at(body["steps"], 1)["detail"] =~ "22 results"
    assert Enum.at(body["steps"], 2)["detail"] =~ "collected 2 jobs"
    assert Enum.at(body["steps"], 3)["detail"] =~ "1/10 verified"
    assert Enum.at(body["steps"], 3)["detail"] =~ "Senior Elixir Engineer at BairesDev"
  end

  test "rejects job step parameters outside the allowlist", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "apply_jobs", "max_applications" => 99}]
      })

    assert %{"ok" => false, "error" => error} = json_response(conn, 422)
    assert error =~ "max_applications"
  end

  test "microtask arms run one intelligence cycle with predict", %{conn: conn} do
    steps =
      Enum.map(
        ~w(sense_skeleton collect_filesystem collect_database process_pressure
           analyze_security disseminate_tabs),
        &%{"action" => &1}
      )

    conn = post(conn, "/api/surface-events/run", %{"steps" => steps})
    body = json_response(conn, 200)
    assert body["ok"] == true
    assert length(body["steps"]) == 6
    assert Enum.all?(body["steps"], & &1["ok"])
    assert Enum.at(body["steps"], 0)["phase"] == "planning_and_direction"
    assert Enum.at(body["steps"], 0)["predict"]["next_action"] == "collect_filesystem"
    assert Enum.at(body["steps"], 5)["phase"] == "dissemination"
    assert Enum.at(body["steps"], 5)["predict"]["next_action"] == "sense_skeleton"
  end

  test "microtask arms refuse parameters", %{conn: conn} do
    conn =
      post(conn, "/api/surface-events/run", %{
        "steps" => [%{"action" => "sense_skeleton", "path" => "/etc"}]
      })

    assert %{"ok" => false, "error" => error} = json_response(conn, 422)
    assert error =~ "invalid parameters"
  end
end
