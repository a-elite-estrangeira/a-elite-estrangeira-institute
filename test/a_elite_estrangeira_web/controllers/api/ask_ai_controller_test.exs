defmodule AEliteEstrangeiraWeb.Api.AskAIControllerTest do
  use AEliteEstrangeiraWeb.ConnCase, async: false

  test "muse model answers on the direct path without mission control", %{conn: conn} do
    conn =
      post(conn, "/api/ask-ai", %{
        "model" => "muse",
        "messages" => [%{"role" => "user", "content" => "What is open?"}],
        "context" => %{"path" => "/", "museLoaded" => false}
      })

    assert %{"content" => content, "model" => "muse", "route" => "direct"} =
             json_response(conn, 200)

    assert content =~ "direct path from /"
    assert content =~ "without Mission Control open"
    assert content =~ "What is open?"
  end

  test "mission step answers directly with draft and marker before the last step", %{conn: conn} do
    text =
      "Mission Mode event. Objective: Check the surface. Known: home page. " <>
        "To discover: whether it answers. Step 1/3. Answer with [DRAFT] for the next step " <>
        "and end with [CONTINUE] to continue, or [BLOCK] when blocked."

    conn =
      post(conn, "/api/ask-ai", %{
        "model" => "muse",
        "mode" => "mission",
        "messages" => [%{"role" => "user", "content" => text}],
        "context" => %{"path" => "/", "museLoaded" => false}
      })

    assert %{"content" => content, "route" => "direct"} = json_response(conn, 200)
    assert content =~ "[DRAFT] Step 1/3"
    assert content =~ "Objective: Check the surface."
    assert String.ends_with?(content, "[CONTINUE]")
  end

  test "last mission step closes the ring without the continue marker", %{conn: conn} do
    text =
      "Mission Mode event. Objective: Check the surface. Known: home page. " <>
        "To discover: whether it answers. Step 3/3. Draft: done. Answer with [DRAFT] " <>
        "for the next step and end with [CONTINUE] to continue, or [BLOCK] when blocked."

    conn =
      post(conn, "/api/ask-ai", %{
        "model" => "muse",
        "mode" => "mission",
        "messages" => [%{"role" => "user", "content" => text}]
      })

    assert %{"content" => content} = json_response(conn, 200)
    assert content =~ "[DRAFT] Step 3/3"
    assert String.ends_with?(content, "Ring verified.")
    refute content =~ "[CONTINUE]"
  end

  test "ask ai modes keep answering and unknown models fall back to ask ai", %{conn: conn} do
    conn =
      post(conn, "/api/ask-ai", %{
        "model" => "unknown",
        "mode" => "training",
        "messages" => [%{"role" => "user", "content" => "Training Mode"}]
      })

    assert %{"content" => "Training Mode ready.", "model" => "ask-ai"} =
             json_response(conn, 200)
  end

  test "mission mode still reports the sensed surface when provided", %{conn: conn} do
    conn =
      post(conn, "/api/ask-ai", %{
        "mode" => "mission",
        "messages" => [%{"role" => "user", "content" => "Mission Mode"}],
        "context" => %{
          "surface" => "institute",
          "path" => "/",
          "elements" => 10,
          "elementTypes" => 3,
          "museLoaded" => false
        }
      })

    assert %{"content" => content, "prompt" => prompt} = json_response(conn, 200)
    assert content =~ "Surface: institute (/)"
    assert content =~ "Muse loaded: false"
    assert prompt =~ "virtual operator"
  end
end
