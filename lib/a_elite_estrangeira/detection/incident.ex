defmodule AEliteEstrangeira.Detection.Incident do
  @moduledoc false

  @stages [
    :preparation,
    :identification,
    :containment,
    :eradication,
    :reporting,
    :recovery,
    :remediation,
    :lessons
  ]

  def stages, do: @stages

  def transition(incident, :containment) do
    scope = Map.get(incident, :scope)

    if scope == %{} or is_nil(scope) do
      {:error, :no_scope}
    else
      advance(incident, :containment)
    end
  end

  def transition(incident, stage) when stage in @stages, do: advance(incident, stage)
  def transition(_incident, _stage), do: {:error, :unknown_stage}

  def gate(incident, stage) do
    []
    |> require(incident, stage, :containment, [
      :area_secured,
      :acquisition_write_blocked,
      :acquisition_hash_verified,
      :destination_media_sanitized,
      :forensic_backup_sealed,
      :evidence_copy_separate,
      :volatile_capture_decided,
      :credential_rotation_planned,
      :technical_report_current
    ])
    |> require(incident, stage, :eradication, [
      :cause_identified,
      :vector_closed,
      :neighbor_scan_completed,
      :vulnerability_scan_completed
    ])
    |> require(incident, stage, :reporting, [
      :technical_report_current,
      :management_report_current
    ])
    |> require(incident, stage, :recovery, [
      :eradication_complete,
      :restore_source_known_good,
      :integrity_diff_clean,
      :owner_approved_return,
      :recurrence_monitoring,
      :functionality_validated,
      :formal_report_ready
    ])
    |> require(incident, stage, :remediation, [
      :short_term_remediation_done,
      :long_term_remediation_planned,
      :root_cause_addressed
    ])
    |> require(incident, stage, :lessons, [
      :report_reviewed,
      :recommendations_sent,
      :follow_up_scheduled
    ])
    |> add_gap(
      stage == :containment and
        Map.get(incident, :isolation_decision, :undecided) == :undecided,
      :isolation_undecided
    )
    |> add_gap(
      stage == :containment and Map.get(incident, :severity, :medium) in [:high, :critical] and
        not Map.get(incident, :management_notified, false),
      :management_not_notified
    )
    |> add_gap(
      stage == :lessons and
        not (Map.get(incident, :consensus_reached, false) or
               Map.get(incident, :dissent_recorded, false)),
      :consensus_and_dissent_absent
    )
    |> add_gap(
      stage == :lessons and Map.get(incident, :preparation_updates, []) == [],
      :preparation_updates_absent
    )
  end

  defp advance(incident, stage) do
    current = Map.get(incident, :stage, :preparation)
    current_index = Enum.find_index(@stages, &(&1 == current))
    target_index = Enum.find_index(@stages, &(&1 == stage))

    cond do
      is_nil(current_index) ->
        {:error, :unknown_stage}

      target_index > current_index + 1 ->
        {:error, {:stage_skipped, Enum.at(@stages, current_index + 1)}}

      target_index < current_index ->
        {:error, {:stage_reversed, current}}

      true ->
        case gate(incident, stage) do
          [] -> {:ok, Map.put(incident, :stage, stage)}
          gaps -> {:error, {:gate_blocked, stage, gaps}}
        end
    end
  end

  defp require(gaps, incident, stage, stage, fields) do
    gaps ++ Enum.reject(fields, &Map.get(incident, &1, false))
  end

  defp require(gaps, _incident, _stage, _target, _fields), do: gaps

  defp add_gap(gaps, true, gap), do: gaps ++ [gap]
  defp add_gap(gaps, false, _gap), do: gaps
end
