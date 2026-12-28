defmodule AEliteEstrangeira.BrowserProfileImport do
  @moduledoc false

  @profile_name "Personal"
  @linkedin_url "https://www.linkedin.com/feed/"
  @excluded_dirs MapSet.new([
                   "Cache",
                   "Code Cache",
                   "GPUCache",
                   "DawnCache",
                   "DawnGraphiteCache",
                   "DawnWebGPUCache",
                   "GrShaderCache",
                   "ShaderCache",
                   "Service Worker",
                   "adblock_cache",
                   "Crashpad",
                   "blob_storage"
                 ])
  @excluded_files MapSet.new(["lockfile", "LOCK"])

  def profile_name, do: @profile_name
  def linkedin_url, do: @linkedin_url
  def excluded_dirs, do: @excluded_dirs |> MapSet.to_list() |> Enum.sort()

  def brave_user_data_dir(opts \\ []) do
    opts[:source_root] || System.get_env("BRAVE_USER_DATA") ||
      case System.get_env("LOCALAPPDATA") do
        nil -> nil
        local -> Path.join([local, "BraveSoftware", "Brave-Browser", "User Data"])
      end
  end

  def browser_data_dir(opts \\ []) do
    opts[:browser_data_dir] || System.get_env("BROWSER_DATA_DIR") ||
      Path.join(institute_root(), "browser-data")
  end

  defp institute_root do
    cwd = File.cwd!()

    cwd
    |> Path.split()
    |> Enum.reduce([], fn part, acc -> acc ++ [Path.join(acc ++ [part])] end)
    |> Enum.reverse()
    |> Enum.find(cwd, fn dir ->
      File.regular?(Path.join(dir, "mix.exs")) and File.regular?(Path.join(dir, "Cargo.toml"))
    end)
  end

  def import_dir(opts \\ []) do
    Path.join([browser_data_dir(opts), "imported", "brave-personal"])
  end

  def detect(opts \\ []) do
    case brave_user_data_dir(opts) do
      nil ->
        []

      root ->
        if File.dir?(root) do
          root
          |> File.ls!()
          |> Enum.filter(&profile_dir?/1)
          |> Enum.map(&profile_metadata(root, &1))
          |> Enum.reject(&is_nil/1)
          |> Enum.sort_by(fn profile -> {profile.name != @profile_name, profile.name} end)
        else
          []
        end
    end
  rescue
    _ -> []
  end

  def personal(opts \\ []) do
    Enum.find(detect(opts), &(&1.name == @profile_name))
  end

  def import_personal(opts \\ []) do
    with %{} = profile <- personal(opts) || {:error, :personal_not_found},
         root when is_binary(root) <- brave_user_data_dir(opts) do
      dest = import_dir(opts)
      parent = Path.dirname(dest)
      unique = System.unique_integer([:positive])
      staging = dest <> ".staging-#{unique}"
      user_data = Path.join(staging, "User Data")
      profile_dest = Path.join(user_data, profile.dir)

      File.mkdir_p!(profile_dest)

      local_state =
        copy_file(
          Path.join(root, "Local State"),
          Path.join(user_data, "Local State")
        )

      copied = copy_tree(Path.join(root, profile.dir), profile_dest)
      files = copied.files + local_state.files
      bytes = copied.bytes + local_state.bytes
      skipped = copied.skipped + local_state.skipped
      backup = backup_existing(dest, parent)

      case File.rename(staging, dest) do
        :ok ->
          metadata = %{
            "browser" => "Brave",
            "profile" => @profile_name,
            "profile_dir" => profile.dir,
            "source" => "Brave User Data",
            "destination" => "browser-data/imported/brave-personal",
            "imported_at" =>
              DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
            "files" => files,
            "bytes" => bytes,
            "skipped_locked_or_unreadable" => skipped,
            "caches_excluded" => excluded_dirs(),
            "backup" => backup,
            "session_route" => "original_profile",
            "session_note" =>
              "Encrypted session state is bound to the original browser profile; the imported copy carries profile data and Career Control opens the original Personal profile for the signed-in session."
          }

          File.write!(Path.join(dest, "import.json"), Jason.encode!(metadata, pretty: true))
          {:ok, metadata}

        {:error, reason} ->
          File.rm_rf(staging)
          {:error, reason}
      end
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  def import_status(opts \\ []) do
    dest = import_dir(opts)
    metadata_path = Path.join(dest, "import.json")

    cond do
      File.regular?(metadata_path) ->
        case metadata_path |> File.read!() |> Jason.decode() do
          {:ok, metadata} -> Map.put(metadata, "state", "imported")
          _ -> %{"state" => "present_without_metadata"}
        end

      File.dir?(dest) ->
        %{"state" => "present_without_metadata"}

      true ->
        nil
    end
  rescue
    _ -> nil
  end

  def remove_import(opts \\ [], confirm \\ false)

  def remove_import(_opts, confirm) when confirm != true, do: {:error, :confirmation_required}

  def remove_import(opts, true) do
    dest = import_dir(opts)

    case File.rm_rf(dest) do
      {:ok, _} -> :ok
      {:error, reason, _} -> {:error, reason}
    end
  end

  def classify_window_titles(titles) when is_list(titles) do
    linkedin =
      Enum.filter(titles, fn title ->
        is_binary(title) and String.contains?(title, "LinkedIn")
      end)

    cond do
      Enum.any?(linkedin, &(not sign_in_title?(&1))) -> :active
      linkedin != [] -> :expired
      true -> :unknown
    end
  end

  def classify_window_titles(_titles), do: :unknown

  def check_session(opts \\ []) do
    titles = opts[:window_titles] || brave_window_titles()
    state = classify_window_titles(titles)

    %{
      state: state,
      checked_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
      profile: @profile_name,
      route: "original_profile"
    }
  end

  def open_personal_surface(opts \\ []) do
    with %{} = profile <- personal(opts) || {:error, :personal_not_found},
         exe when is_binary(exe) <- brave_exe(opts) || {:error, :brave_not_found} do
      args = ["--profile-directory=#{profile.dir}", @linkedin_url]

      case opts[:runner] do
        runner when is_function(runner, 2) -> runner.(exe, args)
        _ -> launch_detached(exe, args)
      end
    end
  end

  def brave_exe(opts \\ []) do
    candidates =
      [
        opts[:brave_exe],
        System.get_env("BRAVE_EXE"),
        join_env("ProgramFiles", ["BraveSoftware", "Brave-Browser", "Application", "brave.exe"]),
        join_env("ProgramFiles(x86)", [
          "BraveSoftware",
          "Brave-Browser",
          "Application",
          "brave.exe"
        ]),
        join_env("LOCALAPPDATA", ["BraveSoftware", "Brave-Browser", "Application", "brave.exe"])
      ]
      |> Enum.reject(&is_nil/1)

    Enum.find(candidates, &File.regular?/1)
  end

  defp profile_dir?("Default"), do: true
  defp profile_dir?("Profile " <> _rest), do: true
  defp profile_dir?(_name), do: false

  defp profile_metadata(root, dir) do
    path = Path.join(root, dir)
    preferences = Path.join(path, "Preferences")

    with true <- File.dir?(path),
         {:ok, content} <- File.read(preferences),
         {:ok, %{"profile" => %{"name" => name}}} when is_binary(name) <- Jason.decode(content) do
      stats = if name == @profile_name, do: tree_stats(path), else: %{files: nil, bytes: nil}
      modified = modified_at(path)

      %{
        browser: "Brave",
        name: name,
        dir: dir,
        path: path,
        files: stats.files,
        bytes: stats.bytes,
        modified_at: modified,
        importable: name == @profile_name
      }
    else
      _ -> nil
    end
  end

  defp tree_stats(path) do
    case File.ls(path) do
      {:ok, entries} ->
        Enum.reduce(entries, %{files: 0, bytes: 0}, fn entry, acc ->
          child = Path.join(path, entry)

          cond do
            symlink?(child) ->
              acc

            File.dir?(child) and MapSet.member?(@excluded_dirs, entry) ->
              acc

            File.dir?(child) ->
              stats = tree_stats(child)
              %{files: acc.files + stats.files, bytes: acc.bytes + stats.bytes}

            File.regular?(child) ->
              %{files: acc.files + 1, bytes: acc.bytes + file_size(child)}

            true ->
              acc
          end
        end)

      _ ->
        %{files: 0, bytes: 0}
    end
  end

  defp copy_tree(source, dest) do
    File.mkdir_p!(dest)

    case File.ls(source) do
      {:ok, entries} ->
        Enum.reduce(entries, %{files: 0, bytes: 0, skipped: 0}, fn entry, acc ->
          source_child = Path.join(source, entry)
          dest_child = Path.join(dest, entry)

          cond do
            symlink?(source_child) ->
              acc

            File.dir?(source_child) and MapSet.member?(@excluded_dirs, entry) ->
              acc

            File.dir?(source_child) ->
              copied = copy_tree(source_child, dest_child)
              merge_counts(acc, copied)

            excluded_file?(entry) ->
              acc

            File.regular?(source_child) ->
              merge_counts(acc, copy_file(source_child, dest_child))

            true ->
              acc
          end
        end)

      _ ->
        %{files: 0, bytes: 0, skipped: 1}
    end
  end

  defp copy_file(source, dest) do
    File.mkdir_p!(Path.dirname(dest))

    case File.cp(source, dest) do
      :ok -> %{files: 1, bytes: file_size(dest), skipped: 0}
      {:error, _} -> %{files: 0, bytes: 0, skipped: 1}
    end
  end

  defp merge_counts(left, right) do
    %{
      files: left.files + right.files,
      bytes: left.bytes + right.bytes,
      skipped: left.skipped + right.skipped
    }
  end

  defp symlink?(path) do
    case File.lstat(path) do
      {:ok, %{type: :symlink}} -> true
      _ -> false
    end
  end

  defp excluded_file?(entry) do
    MapSet.member?(@excluded_files, entry) or String.starts_with?(entry, "Singleton")
  end

  defp backup_existing(dest, parent) do
    if File.exists?(dest) do
      stamp =
        DateTime.utc_now()
        |> Calendar.strftime("%Y%m%d%H%M%S")

      backup = Path.join(parent, "brave-personal.backup-#{stamp}")

      case File.rename(dest, backup) do
        :ok -> Path.basename(backup)
        _ -> nil
      end
    end
  end

  defp file_size(path) do
    case File.stat(path) do
      {:ok, %{size: size}} -> size
      _ -> 0
    end
  end

  defp modified_at(path) do
    case File.stat(path, time: :posix) do
      {:ok, %{mtime: mtime}} ->
        mtime
        |> DateTime.from_unix!()
        |> DateTime.truncate(:second)
        |> DateTime.to_iso8601()

      _ ->
        nil
    end
  end

  defp sign_in_title?(title) do
    downcased = String.downcase(title)
    String.contains?(downcased, "login") or String.contains?(downcased, "sign in")
  end

  defp brave_window_titles do
    command =
      "Get-Process brave -ErrorAction SilentlyContinue | " <>
        "Where-Object { $_.MainWindowTitle } | ForEach-Object { $_.MainWindowTitle }"

    case System.cmd("powershell", ["-NoProfile", "-Command", command], stderr_to_stdout: true) do
      {output, 0} -> String.split(output, ~r/\r?\n/, trim: true)
      _ -> []
    end
  rescue
    _ -> []
  end

  def launch_command(exe, args) do
    quoted_args = Enum.map_join(args, ",", &("'" <> String.replace(&1, "'", "''") <> "'"))

    quoted_exe =
      "'" <> (exe |> String.replace("/", "\\") |> String.replace("'", "''")) <> "'"

    "Start-Process -FilePath #{quoted_exe} -ArgumentList @(" <> quoted_args <> ")"
  end

  defp launch_detached(exe, args) do
    command = launch_command(exe, args)

    case System.cmd("powershell", ["-NoProfile", "-Command", command], stderr_to_stdout: true) do
      {_output, 0} -> :ok
      {output, _} -> {:error, String.trim(output)}
    end
  rescue
    error -> {:error, Exception.message(error)}
  end

  defp join_env(name, parts) do
    case System.get_env(name) do
      nil -> nil
      base -> Path.join([base | parts])
    end
  end
end
