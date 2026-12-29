defmodule AEliteEstrangeira.CareerResume do
  @moduledoc false

  alias AEliteEstrangeira.PdfDocument

  @name "Kauã Silbershlach Parodes"
  @headline "Cyber Adversary Intelligence Architect"
  @variants [:full, :lean]
  @file_pattern ~r/^kaua-silbershlach-parodes-resume-(full|lean)-(\d{4}-\d{2}-\d{2})\.pdf$/
  @attached_pattern ~r/[A-Za-z0-9][A-Za-z0-9._-]*\.pdf/i

  def name, do: @name
  def headline, do: @headline
  def variants, do: @variants

  def default_dir do
    Path.join([System.user_home!(), "Downloads", "A Elite Estrangeira Resumes"])
  end

  def configured_dir do
    Application.get_env(:a_elite_estrangeira, :career_resume_dir) || default_dir()
  end

  def file_name(variant, date \\ Date.utc_today()) when variant in @variants do
    "kaua-silbershlach-parodes-resume-#{variant}-#{Date.to_iso8601(date)}.pdf"
  end

  def generate(arg \\ [])

  def generate(dir) when is_binary(dir), do: generate(dir: dir)

  def generate(opts) when is_list(opts) do
    dir = Keyword.get(opts, :dir) || default_dir()
    date = Keyword.get(opts, :date) || Date.utc_today()

    with :ok <- File.mkdir_p(dir),
         {:ok, resumes} <- write_all(dir, date) do
      {:ok,
       %{
         dir: dir,
         generated_at: DateTime.utc_now() |> DateTime.truncate(:second) |> DateTime.to_iso8601(),
         resumes: resumes
       }}
    else
      {:error, reason} -> {:error, reason}
    end
  end

  def existing(opts \\ []) when is_list(opts) do
    dir = Keyword.get(opts, :dir) || default_dir()

    case File.ls(dir) do
      {:ok, names} ->
        names
        |> Enum.flat_map(fn name ->
          case Regex.run(@file_pattern, name) do
            [_, variant, date] -> [{variant, date, name}]
            _ -> []
          end
        end)
        |> Enum.group_by(&elem(&1, 0))
        |> Enum.map(fn {_variant, entries} -> Enum.max_by(entries, &elem(&1, 1)) end)
        |> Enum.sort_by(fn {variant, _date, _name} -> variant_order(variant) end)
        |> Enum.flat_map(fn {variant, _date, name} ->
          case metadata(variant, Path.join(dir, name)) do
            {:ok, meta} -> [meta]
            {:error, _reason} -> []
          end
        end)

      {:error, _reason} ->
        []
    end
  end

  def parse_state(names) when is_list(names) do
    names
    |> Enum.flat_map(&attached_in/1)
    |> Enum.uniq_by(&String.downcase/1)
  end

  def parse_state(_names), do: []

  def pdf(variant, date \\ Date.utc_today()) when variant in @variants do
    PdfDocument.build(lines(variant, date))
  end

  defp write_all(dir, date) do
    Enum.reduce_while(@variants, {:ok, []}, fn variant, {:ok, acc} ->
      path = Path.join(dir, file_name(variant, date))

      with :ok <- File.write(path, pdf(variant, date)),
           {:ok, meta} <- metadata(to_string(variant), path) do
        {:cont, {:ok, acc ++ [meta]}}
      else
        {:error, reason} -> {:halt, {:error, reason}}
      end
    end)
  end

  defp metadata(variant, path) do
    with {:ok, content} <- File.read(path) do
      {:ok,
       %{
         variant: variant,
         name: Path.basename(path),
         path: path,
         size: byte_size(content),
         sha256: :crypto.hash(:sha256, content) |> Base.encode16(case: :lower)
       }}
    end
  end

  defp variant_order("full"), do: 0
  defp variant_order("lean"), do: 1
  defp variant_order(_variant), do: 2

  defp attached_in(name) when is_binary(name) do
    trimmed = String.trim(name)

    if String.ends_with?(String.downcase(trimmed), ".pdf") and
         not String.contains?(trimmed, [" ", "\n", "\r", "\t"]) do
      [trimmed |> String.replace("\\", "/") |> Path.basename()]
    else
      @attached_pattern
      |> Regex.scan(trimmed)
      |> List.flatten()
    end
  end

  defp attached_in(_name), do: []

  defp lines(:full, date) do
    [
      {@name, 18, :bold},
      {@headline, 12},
      "Brazil",
      "President, A Elite Estrangeira Institute",
      "",
      {"Summary", 12, :bold},
      "Cyber adversary intelligence architect based in Brazil and President of the A Elite " <>
        "Estrangeira Institute, where he designs and builds a local-first security institute " <>
        "platform: an Elixir/Phoenix LiveView application with a Rust native shell. The work " <>
        "combines surface automation, a five-phase intelligence cycle with checks between " <>
        "phases, dark-web monitoring simulation, and deterministic Windows provisioning. Every " <>
        "claim in this resume describes work that exists in the running project and can be shown.",
      "",
      {"Selected work - A Elite Estrangeira Institute", 12, :bold},
      "- Institute platform: an Elixir/Phoenix LiveView application delivered through a Rust " <>
        "native shell, developed as one coherent system rather than disconnected tools, with " <>
        "the same codebase serving the interface and the automation backend.",
      "- Surface automation: an element catalog of 105 types across 18 families and 9 axes " <>
        "that lets automation recognize, locate and act on interface elements across web and " <>
        "native surfaces.",
      "- Intelligence cycle: a five-phase cycle - Planning and Direction, Collection, " <>
        "Processing, Analysis and Production, Dissemination - with explicit checks between " <>
        "phases, so unverified material is declared as unverified instead of presented as settled.",
      "- DwB monitoring: dark-web monitoring with a SIEM dispatcher simulation that routes " <>
        "findings without ever revealing the log source behind them.",
      "- WhatsApp leads simulation: a simulated WhatsApp leads workspace served by its own API.",
      "- Windows provisioning: deterministic Windows provisioning plus preparation of an " <>
        "installation image, so a fresh machine converges to the same known state every time.",
      "- Continuous-advance automation: automation organized in verified rings, where each " <>
        "verified ring supports the next advance, so progress compounds on checked ground " <>
        "instead of assumed state.",
      "- Applied study: a structured security curriculum worked checkpoint by checkpoint and " <>
        "applied directly to the project, hardening one part of the system at a time instead " <>
        "of collecting theory apart from the build.",
      "",
      {"Technical focus", 12, :bold},
      "Elixir and Phoenix LiveView; Rust native shell; surface and desktop automation; " <>
        "intelligence-cycle design with phase checks; monitoring and SIEM dispatch simulation; " <>
        "API design; deterministic Windows provisioning and installation-image preparation.",
      "",
      {"Affiliation", 12, :bold},
      "Technology institute affiliation as shown on public profile.",
      "",
      {"Working principles", 12, :bold},
      "- Proven data only: no invented experience and no invented dates.",
      "- Verification before advance: a step counts when it has been checked, not when it " <>
        "was attempted.",
      "- Declared uncertainty: what is not verified is labeled as not verified.",
      "",
      "Generated #{Date.to_iso8601(date)}. Claims in this document describe existing, " <>
        "demonstrable work."
    ]
  end

  defp lines(:lean, date) do
    [
      {@name, 18, :bold},
      {@headline, 12},
      "Brazil - President, A Elite Estrangeira Institute",
      "Affiliation: technology institute, as shown on public profile.",
      "",
      "Builds a local-first security institute platform in Elixir/Phoenix LiveView with a " <>
        "Rust native shell, combining surface automation, a checked five-phase intelligence " <>
        "cycle, monitoring simulation and deterministic Windows provisioning.",
      "",
      {"Selected work", 12, :bold},
      "- Surface automation element catalog: 105 types, 18 families, 9 axes.",
      "- Five-phase intelligence cycle with checks between phases.",
      "- DwB monitoring with SIEM dispatcher simulation; log source never revealed.",
      "- WhatsApp leads simulation with its own API.",
      "- Deterministic Windows provisioning and installation-image preparation.",
      "- Continuous-advance automation: each verified ring supports the next advance.",
      "- Structured security curriculum applied checkpoint by checkpoint to the project.",
      "",
      {"Technical focus", 12, :bold},
      "Elixir, Phoenix LiveView, Rust, surface automation, intelligence-cycle design, " <>
        "monitoring simulation, Windows provisioning.",
      "",
      "Generated #{Date.to_iso8601(date)}. Every claim describes existing, demonstrable work."
    ]
  end
end
