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

    previous = System.get_env("ELITE_OPERATOR_TOOL")
    System.put_env("ELITE_OPERATOR_TOOL", tool)

    on_exit(fn ->
      Application.delete_env(:a_elite_estrangeira, :career_resume_dir)
      File.rm_rf(dir)

      if previous,
        do: System.put_env("ELITE_OPERATOR_TOOL", previous),
        else: System.delete_env("ELITE_OPERATOR_TOOL")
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
end
