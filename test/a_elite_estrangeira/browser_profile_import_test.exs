defmodule AEliteEstrangeira.BrowserProfileImportTest do
  use ExUnit.Case, async: false

  alias AEliteEstrangeira.BrowserProfileImport

  setup do
    root =
      Path.join(
        System.tmp_dir!(),
        "elite-browser-import-#{System.unique_integer([:positive])}"
      )

    source = Path.join(root, "User Data")
    browser_data = Path.join(root, "browser-data")
    personal = Path.join(source, "Default")
    other = Path.join(source, "Profile 1")

    File.mkdir_p!(Path.join(personal, "Network"))
    File.mkdir_p!(Path.join(personal, "Cache"))
    File.mkdir_p!(other)
    File.write!(Path.join(source, "Local State"), "dummy-local-state")

    File.write!(
      Path.join(personal, "Preferences"),
      Jason.encode!(%{profile: %{name: "Personal"}})
    )

    File.write!(Path.join(personal, "Bookmarks"), "dummy-bookmarks")
    File.write!(Path.join(personal, "Network/Cookies"), "dummy-encrypted-store")
    File.write!(Path.join(personal, "Cache/heavy"), "dummy-cache")
    File.write!(Path.join(personal, "SingletonLock"), "dummy-lock")
    File.write!(Path.join(other, "Preferences"), Jason.encode!(%{profile: %{name: "Other"}}))

    on_exit(fn -> File.rm_rf(root) end)

    {:ok, source: source, browser_data: browser_data, personal: personal}
  end

  test "detects profiles by metadata and marks only Personal importable", context do
    profiles =
      BrowserProfileImport.detect(
        source_root: context.source,
        browser_data_dir: context.browser_data
      )

    assert Enum.map(profiles, & &1.name) == ["Personal", "Other"]
    assert hd(profiles).importable
    refute List.last(profiles).importable
    assert hd(profiles).files >= 4
  end

  test "imports Personal opaquely, excludes caches and records metadata only", context do
    assert {:ok, metadata} =
             BrowserProfileImport.import_personal(
               source_root: context.source,
               browser_data_dir: context.browser_data
             )

    dest =
      BrowserProfileImport.import_dir(browser_data_dir: context.browser_data)

    assert metadata["profile"] == "Personal"
    assert metadata["session_route"] == "original_profile"
    assert metadata["files"] >= 4
    assert File.regular?(Path.join(dest, "User Data/Local State"))
    assert File.regular?(Path.join(dest, "User Data/Default/Bookmarks"))
    assert File.regular?(Path.join(dest, "User Data/Default/Network/Cookies"))
    refute File.exists?(Path.join(dest, "User Data/Default/Cache"))
    refute File.exists?(Path.join(dest, "User Data/Default/SingletonLock"))
    refute File.exists?(Path.join(dest, "User Data/Profile 1"))
    assert File.regular?(Path.join(context.personal, "Bookmarks"))

    status = BrowserProfileImport.import_status(browser_data_dir: context.browser_data)
    assert status["state"] == "imported"
    refute Map.has_key?(status, "cookie")
    refute Map.has_key?(status, "token")
  end

  test "reimport backs up the previous import and removal requires confirmation", context do
    opts = [source_root: context.source, browser_data_dir: context.browser_data]
    assert {:ok, _} = BrowserProfileImport.import_personal(opts)
    assert {:ok, metadata} = BrowserProfileImport.import_personal(opts)
    assert metadata["backup"] =~ "brave-personal.backup-"

    assert {:error, :confirmation_required} =
             BrowserProfileImport.remove_import([browser_data_dir: context.browser_data], false)

    assert :ok =
             BrowserProfileImport.remove_import([browser_data_dir: context.browser_data], true)

    assert BrowserProfileImport.import_status(browser_data_dir: context.browser_data) == nil
  end

  test "missing Personal stops before importing another profile", context do
    File.write!(
      Path.join(context.personal, "Preferences"),
      Jason.encode!(%{profile: %{name: "Renamed"}})
    )

    assert {:error, :personal_not_found} =
             BrowserProfileImport.import_personal(
               source_root: context.source,
               browser_data_dir: context.browser_data
             )

    refute File.exists?(BrowserProfileImport.import_dir(browser_data_dir: context.browser_data))
  end

  test "session health uses visible window titles only" do
    assert BrowserProfileImport.classify_window_titles(["Feed | LinkedIn - Brave"]) == :active

    assert BrowserProfileImport.classify_window_titles([
             "LinkedIn Login, Sign in | LinkedIn - Brave"
           ]) == :expired

    assert BrowserProfileImport.classify_window_titles(["Brave"]) == :unknown
    assert BrowserProfileImport.classify_window_titles(nil) == :unknown
  end

  test "open surface targets the original Personal profile directory", context do
    parent = self()
    exe = Path.join(context.source, "brave.exe")
    File.write!(exe, "dummy")

    runner = fn launched_exe, args ->
      send(parent, {:launched, launched_exe, args})
      :ok
    end

    assert :ok =
             BrowserProfileImport.open_personal_surface(
               source_root: context.source,
               browser_data_dir: context.browser_data,
               brave_exe: exe,
               runner: runner
             )

    assert_received {:launched, ^exe, ["--profile-directory=Default", url]}
    assert url == "https://www.linkedin.com/feed/"
  end

  test "launch command passes profile and URL as one argument list" do
    command =
      BrowserProfileImport.launch_command("C:/Program Files/Brave/brave.exe", [
        "--profile-directory=Default",
        "https://www.linkedin.com/feed/"
      ])

    assert command =~ "-ArgumentList @('--profile-directory=Default',"
    assert command =~ "'https://www.linkedin.com/feed/')"
    assert command =~ "C:\\Program Files\\Brave\\brave.exe"
  end
end
