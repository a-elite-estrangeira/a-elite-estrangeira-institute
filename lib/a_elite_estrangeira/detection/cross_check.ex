defmodule AEliteEstrangeira.Detection.CrossCheck do
  @moduledoc false

  @families %{
    "dwb_log_scan" => :dwb_log_files,
    "log_file" => :dwb_log_files,
    "log_files" => :dwb_log_files,
    "cookies" => :dwb_log_files,
    "passwords" => :dwb_log_files,
    "autofill" => :dwb_log_files,
    "google_accounts" => :dwb_log_files,
    "information" => :dwb_log_files,
    "domain_detect" => :dwb_log_files,
    "navigation_event" => :navigation,
    "navigation" => :navigation,
    "institute_log_event" => :institute_log,
    "institute_log" => :institute_log,
    "catalog_action" => :institute_log,
    "surface_catalog" => :surface_catalog,
    "catalog_spy" => :surface_catalog,
    "browser_profile" => :browser_profile,
    "security_kpi_event" => :security_kpi,
    "security_kpi" => :security_kpi
  }

  def process(executions) when is_list(executions) do
    {kept, _seen, duplicates, invalid, unmapped} =
      Enum.reduce(executions, {[], MapSet.new(), 0, 0, 0}, fn execution,
                                                              {kept, seen, duplicates, invalid,
                                                               unmapped} ->
        case normalize_execution(execution) do
          {:ok, normalized} ->
            key = {normalized.process_hash, normalized.family}

            cond do
              MapSet.member?(seen, key) ->
                {kept, seen, duplicates + 1, invalid, unmapped}

              normalized.mapped ->
                {[normalized | kept], MapSet.put(seen, key), duplicates, invalid, unmapped}

              true ->
                {[normalized | kept], MapSet.put(seen, key), duplicates, invalid, unmapped + 1}
            end

          :error ->
            {kept, seen, duplicates, invalid + 1, unmapped}
        end
      end)

    %{
      executions: Enum.reverse(kept),
      input: length(executions),
      duplicates: duplicates,
      invalid: invalid,
      unmapped: unmapped
    }
  end

  def blind_spots(executions) when is_list(executions) do
    executions |> process() |> blind_spots_from()
  end

  def assess(executions) when is_list(executions) do
    processed = process(executions)
    blind_spots = blind_spots_from(processed)
    processes = processed.executions |> Enum.map(& &1.process_hash) |> Enum.uniq() |> length()
    complete = processed.invalid == 0
    verified = processed.unmapped == 0

    gaps =
      []
      |> then(fn gaps ->
        if processed.invalid > 0,
          do:
            gaps ++
              [
                "#{processed.invalid} execution record(s) had no usable process hash and were dropped; collect them again with the hash."
              ],
          else: gaps
      end)
      |> then(fn gaps ->
        if processed.unmapped > 0,
          do:
            gaps ++
              [
                "#{processed.unmapped} source value(s) could not be mapped to a known family; map them before treating corroboration as settled."
              ],
          else: gaps
      end)

    assessment =
      AEliteEstrangeira.Detection.Phases.assessment(%{
        complete: complete,
        verified: verified,
        subject: "the blind-spot list is complete for the collected executions",
        timeframe: "at the time of this check",
        known: [
          "#{processes} process(es) and #{length(processed.executions)} normalized execution record(s) were checked.",
          "#{length(blind_spots)} process(es) rest on fewer than two source families."
        ],
        unknown: ["executions that were never collected cannot appear in this check."],
        gaps: gaps
      })

    %{
      blind_spots: blind_spots,
      processes: processes,
      processing: Map.delete(processed, :executions),
      assessment: assessment
    }
  end

  defp blind_spots_from(processed) do
    processed.executions
    |> Enum.group_by(& &1.process_hash, & &1.family)
    |> Enum.filter(fn {_, families} ->
      families |> Enum.reject(&is_nil/1) |> Enum.uniq() |> length() < 2
    end)
    |> Enum.map(fn {hash, _} -> hash end)
    |> Enum.sort()
  end

  defp normalize_execution(execution) when is_map(execution) do
    hash = Map.get(execution, :process_hash) || Map.get(execution, "process_hash")
    source = Map.get(execution, :source) || Map.get(execution, "source")

    if is_binary(hash) and String.trim(hash) != "" do
      family = family(source)

      {:ok,
       %{
         process_hash: hash |> String.trim() |> String.downcase(),
         family: family,
         mapped: is_atom(family) and not is_nil(family)
       }}
    else
      :error
    end
  end

  defp normalize_execution(_execution), do: :error

  defp family(nil), do: nil

  defp family(source) do
    name =
      source
      |> to_string()
      |> String.trim()
      |> String.downcase()
      |> String.replace(["-", " ", "."], "_")

    if name == "", do: nil, else: Map.get(@families, name, name)
  end
end
