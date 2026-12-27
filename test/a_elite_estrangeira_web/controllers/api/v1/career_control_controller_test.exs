defmodule AEliteEstrangeiraWeb.Api.V1.CareerControlControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  setup do
    dir =
      Path.join(
        System.tmp_dir!(),
        "career-control-resumes-#{System.unique_integer([:positive])}"
      )

    Application.put_env(:a_elite_estrangeira, :career_resume_dir, dir)

    on_exit(fn ->
      Application.delete_env(:a_elite_estrangeira, :career_resume_dir)
      File.rm_rf(dir)
    end)

    %{dir: dir}
  end

  test "generate_resumes returns metadata without file contents and overview lists them",
       %{conn: conn, dir: dir} do
    conn = post(conn, "/api/v1/career-control/actions", %{"action" => "generate_resumes"})
    body = json_response(conn, 200)

    assert body["ok"] == true
    assert body["state"] == "generated"
    assert body["dir"] == dir
    assert [full, lean] = body["resumes"]
    assert full["variant"] == "full"
    assert lean["variant"] == "lean"
    assert full["name"] =~ ~r/^kaua-silbershlach-parodes-resume-full-\d{4}-\d{2}-\d{2}\.pdf$/
    assert lean["name"] =~ ~r/^kaua-silbershlach-parodes-resume-lean-\d{4}-\d{2}-\d{2}\.pdf$/
    assert full["size"] > lean["size"]
    assert String.length(full["sha256"]) == 64
    refute inspect(body) =~ "%PDF"

    assert File.exists?(full["path"])
    assert File.exists?(lean["path"])

    conn = get(build_conn(), "/api/v1/career-control")
    overview = json_response(conn, 200)

    assert overview["actions"] ==
             [
               "import",
               "check_session",
               "remove_import",
               "generate_resumes",
               "swap_resumes",
               "search_jobs",
               "apply_jobs",
               "list_files",
               "select_file",
               "clear_selection"
             ]

    assert Enum.map(overview["resumes"], & &1["name"]) == [full["name"], lean["name"]]
  end

  test "swap_resumes generates then reports operator rings, attached and elapsed",
       %{conn: conn, dir: dir} do
    tool = Path.join(dir, "fake-cdp.py")
    File.mkdir_p!(dir)

    File.write!(tool, """
    import base64, json, sys
    assert sys.argv[1] == "resume_swap"
    payload = json.loads(base64.b64decode(sys.argv[2]))
    assert len(payload["files"]) == 2
    assert payload["files"][0].endswith(".pdf")
    print("noise before result")
    print(json.dumps({"ok": True, "rings": 3, "attached": [payload["files"][0].split("/")[-1], payload["files"][1].split("/")[-1]], "elapsed": 1.5}))
    """)

    previous = System.get_env("ELITE_OPERATOR_TOOL")
    System.put_env("ELITE_OPERATOR_TOOL", tool)

    on_exit(fn ->
      if previous,
        do: System.put_env("ELITE_OPERATOR_TOOL", previous),
        else: System.delete_env("ELITE_OPERATOR_TOOL")
    end)

    conn = post(conn, "/api/v1/career-control/actions", %{"action" => "swap_resumes"})
    body = json_response(conn, 200)

    assert body["ok"] == true
    assert body["state"] == "swapped"
    assert body["rings"] == 3
    assert body["elapsed"] == 1.5
    assert length(body["attached"]) == 2
    assert Enum.all?(body["attached"], &String.ends_with?(&1, ".pdf"))
    assert length(body["resumes"]) == 2
  end

  test "swap_resumes declares operator failure instead of hiding it", %{conn: conn, dir: dir} do
    tool = Path.join(dir, "failing-cdp.py")
    File.mkdir_p!(dir)
    File.write!(tool, "import json\nprint(json.dumps({'ok': False, 'error': 'no surface'}))\n")

    previous = System.get_env("ELITE_OPERATOR_TOOL")
    System.put_env("ELITE_OPERATOR_TOOL", tool)

    on_exit(fn ->
      if previous,
        do: System.put_env("ELITE_OPERATOR_TOOL", previous),
        else: System.delete_env("ELITE_OPERATOR_TOOL")
    end)

    conn = post(conn, "/api/v1/career-control/actions", %{"action" => "swap_resumes"})
    body = json_response(conn, 200)

    assert body["ok"] == false
    assert body["state"] == "error"
    assert body["error"] == "no surface"
    assert length(body["resumes"]) == 2
  end

  test "internal explorer lists, selects and swap uploads the selection",
       %{conn: conn, dir: dir} do
    File.mkdir_p!(dir)
    first = Path.join(dir, "chosen-first.pdf")
    second = Path.join(dir, "chosen-second.pdf")
    File.write!(first, "%PDF-1.4 first")
    File.write!(second, "%PDF-1.4 second")

    conn = post(conn, "/api/v1/career-control/actions", %{"action" => "list_files"})
    body = json_response(conn, 200)
    assert body["ok"] == true
    names = Enum.map(body["explorer"]["entries"], & &1["name"])
    assert "chosen-first.pdf" in names
    assert "chosen-second.pdf" in names

    for path <- [first, second] do
      conn =
        post(build_conn(), "/api/v1/career-control/actions", %{
          "action" => "select_file",
          "path" => path
        })

      assert json_response(conn, 200)["ok"] == true
    end

    tool = Path.join(dir, "fake-cdp.py")

    File.write!(tool, """
    import base64, json, sys
    payload = json.loads(base64.b64decode(sys.argv[2]))
    assert [p.split("/")[-1] for p in payload["files"]] == ["chosen-first.pdf", "chosen-second.pdf"], payload
    print(json.dumps({"ok": True, "route": "external", "rings": [], "attached": "chosen-second.pdf", "elapsed_ms": 10}))
    """)

    previous = System.get_env("ELITE_OPERATOR_TOOL")
    System.put_env("ELITE_OPERATOR_TOOL", tool)

    on_exit(fn ->
      if previous,
        do: System.put_env("ELITE_OPERATOR_TOOL", previous),
        else: System.delete_env("ELITE_OPERATOR_TOOL")
    end)

    conn = post(build_conn(), "/api/v1/career-control/actions", %{"action" => "swap_resumes"})
    body = json_response(conn, 200)
    assert body["ok"] == true
    assert body["attached"] == "chosen-second.pdf"
    assert Enum.map(body["resumes"], & &1["name"]) == ["chosen-first.pdf", "chosen-second.pdf"]
  end

  test "search_jobs runs the operator with the profile config and reports rings",
       %{conn: conn, dir: dir} do
    tool = Path.join(dir, "fake-job-cdp.py")
    File.mkdir_p!(dir)

    File.write!(tool, """
    import base64, json, sys
    assert sys.argv[1] == "job_search"
    payload = json.loads(base64.b64decode(sys.argv[2]))
    assert payload["query"] == "Elixir Phoenix developer remote"
    assert payload["location"] == "Brazil"
    assert payload["filters"]["easy_apply"] is True
    assert payload["apply"] is True
    assert payload["max_applications"] == 10
    print(json.dumps({"event": "ring", "ring": "collect", "count": 1}))
    print(json.dumps({"ok": True, "count": 1, "sent_count": 1,
      "jobs": [{"title": "Senior Elixir Engineer", "company": "BairesDev",
                "location": "Brazil (Remote)", "match_score": 3}],
      "applications": [{"title": "Senior Elixir Engineer",
                        "company": "BairesDev", "status": "sent",
                        "verified": True,
                        "submitted_at": "2026-12-27T15:40:00-0300",
                        "resume_used": "resume-full.pdf"}],
      "rings": [{"ring": "configure_filters"}, {"ring": "search"},
                {"ring": "collect"}, {"ring": "apply"}],
      "elapsed_ms": 42}))
    """)

    previous = System.get_env("ELITE_OPERATOR_TOOL")
    System.put_env("ELITE_OPERATOR_TOOL", tool)

    on_exit(fn ->
      if previous,
        do: System.put_env("ELITE_OPERATOR_TOOL", previous),
        else: System.delete_env("ELITE_OPERATOR_TOOL")
    end)

    conn = post(conn, "/api/v1/career-control/actions", %{"action" => "search_jobs"})
    body = json_response(conn, 200)
    assert body["ok"] == true
    assert body["state"] == "searched"
    assert body["count"] == 1
    assert body["sent_count"] == 1
    assert hd(body["jobs"])["company"] == "BairesDev"
    assert hd(body["applications"])["status"] == "sent"
    assert length(body["rings"]) == 4
    assert body["filters"]["easy_apply"] == true
    assert body["elapsed_ms"] == 42
  end

  test "search_jobs rejects config outside the allowlist without the operator",
       %{conn: conn} do
    conn =
      post(conn, "/api/v1/career-control/actions", %{
        "action" => "search_jobs",
        "max_applications" => 99
      })

    body = json_response(conn, 200)
    assert body["ok"] == false
    assert body["error"] =~ "max_applications"
    assert body["jobs"] == []
  end
end
