defmodule AEliteEstrangeira.MicrotaskTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.Microtask
  alias AEliteEstrangeira.SkeletonStore

  @phases ~w(planning_and_direction collection processing analysis_and_production dissemination)

  test "catalog arms are read-only, one organ each, phases in cycle order" do
    catalog = Microtask.catalog()
    assert length(catalog) == 6
    assert Enum.all?(catalog, &(&1.allowed == "read_only"))
    assert Enum.all?(catalog, &(&1.phase in @phases))
    assert catalog |> Enum.map(& &1.organ) |> Enum.uniq() |> length() == 6

    phase_indexes =
      Enum.map(catalog, &Enum.find_index(@phases, fn phase -> phase == &1.phase end))

    assert phase_indexes == Enum.sort(phase_indexes)
  end

  test "every arm runs against its real organ and predicts the next in cycle order" do
    for arm <- Microtask.catalog() do
      assert {:ok, report} = Microtask.run(arm.action)
      assert report.ok
      assert report.phase == arm.phase
      assert report.organ == arm.organ
      assert is_binary(report.detail) and report.detail != ""
      assert report.predict.next_action in Microtask.actions()
      assert report.predict.budget_ms > 0
      assert report.predict.basis =~ "intelligence cycle order"
    end

    assert {:ok, last} = Microtask.run("disseminate_tabs")
    assert last.predict.next_action == "sense_skeleton"
  end

  test "filesystem detail names each divergent file with its hash" do
    detail =
      Microtask.filesystem_detail(%{
        state: "watching",
        watched: 446,
        changes: %{created: [], changed: ["SOUL.md"], removed: []},
        divergences: ["SOUL.md"],
        divergence_hashes: %{"SOUL.md" => "472212948a9d"}
      })

    assert detail =~ "1 changed"
    assert detail =~ "divergent files: SOUL.md@472212948a9d"
  end

  test "unknown arm is refused" do
    assert {:error, "microtask action not allowed"} = Microtask.run("shell")
  end

  test "catalog definitions exist, slug-named, composed only of catalog arms" do
    root = SkeletonStore.root()
    assert root
    hooks = SkeletonStore.list_hooks(root)
    objectives = Enum.map(hooks, & &1["objective"])

    for {name, objective} <- [
          {"institute-pulse", "Institute pulse: one intelligence cycle over every organ"},
          {"institute-suspension-check",
           "Institute suspension check: pressure absorbed before it reaches a surface"},
          {"institute-custody-watch",
           "Institute custody watch: files, database and security counters"},
          {"mission-dissemination-check",
           "Mission dissemination check: skeleton and tabs on one core"},
          {"open-ask-ai", "Open Ask AI: command opens the panel through the catalog"},
          {"mission-heartbeat",
           "Mission heartbeat: the tunnel machine advances one piston per beat until the ring completes, announcing each piston to the mission surface"},
          {"cinema-review",
           "Cinema review: swap one belonging root file per pass under third-person supervision, and at the declared cycle save the result to MEMORY.md and display it"}
        ] do
      assert objective in objectives
      path = Path.join([root, "hooks", "definitions", "microtask", name <> ".json"])
      assert File.regular?(path)
      hook = Enum.find(hooks, &(&1["objective"] == objective))
      assert hook["name"] == name
      assert hook["family"] == "microtask"
    end

    for name <- ~w(downloads-cycle job-search swap-resume) do
      path = Path.join([root, "hooks", "definitions", "surface", name <> ".json"])
      assert File.regular?(path)
      hook = Enum.find(hooks, &(&1["name"] == name))
      assert hook["family"] == "surface"
    end

    micro_hooks = Enum.filter(hooks, &(&1["family"] == "microtask"))
    assert length(micro_hooks) == 7

    assert Enum.all?(micro_hooks, fn hook ->
             Enum.all?(
               hook["surface"] || [],
               &(&1["action"] in Microtask.actions() or &1["action"] == "open_ask_ai")
             )
           end)

    for hook <- micro_hooks do
      assert hook["known"] =~ "Allowed"
      assert hook["toDiscover"] != ""

      assert hook["maxCycles"] == length(hook["surface"]) or
               (hook["name"] == "cinema-review" and hook["maxCycles"] == 10)
    end
  end
end
