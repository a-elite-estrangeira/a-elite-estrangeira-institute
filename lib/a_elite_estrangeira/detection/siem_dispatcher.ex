defmodule AEliteEstrangeira.Detection.SiemDispatcher do
  @moduledoc false

  require Logger

  @loopback_hosts ["localhost", "127.0.0.1", "::1"]
  @max_transitions 32
  @max_count 10_000_000

  def payload(alert) when is_map(alert) do
    type =
      alert
      |> Map.get(:type, "other")
      |> AEliteEstrangeira.Detection.DetectionLifecycle.normalize_type()

    type = if type == "", do: "other", else: type

    %{severity: severity, sla: sla, action: action} =
      AEliteEstrangeira.Detection.DetectionLifecycle.for_type(type)

    state =
      AEliteEstrangeira.Detection.DetectionLifecycle.normalize_state(
        Map.get(alert, :state) || Map.get(alert, :status)
      )

    language =
      alert
      |> Map.get(:language_code, "en")
      |> AEliteEstrangeira.Detection.LanguageCatalog.summary()

    owner = owner(Map.get(alert, :owner))

    Map.merge(language, %{
      source: "a_elite_estrangeira_institute",
      type: type,
      severity: severity,
      sla: sla,
      action: action,
      state: state,
      status: AEliteEstrangeira.Detection.DetectionLifecycle.status_for(state),
      owner: owner.label,
      owner_hash: owner.hash,
      acknowledged_at: timestamp_or_nil(Map.get(alert, :acknowledged_at)),
      transitions: transitions(Map.get(alert, :transitions)),
      matrix_hash: masked_hash(Map.get(alert, :matrix_hash)),
      host_hwid_hash: masked_hash(Map.get(alert, :host_hwid_hash)),
      token_hash: masked_hash(Map.get(alert, :token_hash)),
      files: count(Map.get(alert, :files)),
      lines: count(Map.get(alert, :lines)),
      detected_at:
        timestamp_or_nil(Map.get(alert, :detected_at)) ||
          DateTime.utc_now() |> DateTime.to_iso8601(),
      value: "[REDACTED_PRIVACY_BY_DESIGN]",
      collection_complete: evidence?(alert, :collection_complete),
      analysis_verified: evidence?(alert, :analysis_verified),
      assessment: payload_assessment(alert),
      analytics: AEliteEstrangeira.Detection.Analytics.alert_summary(alert)
    })
  end

  def valid_url?(url) when is_binary(url) do
    case URI.parse(url) do
      %URI{scheme: scheme, host: host, userinfo: nil, fragment: nil}
      when is_binary(host) and host != "" ->
        host = String.downcase(host)
        loopback = host in @loopback_hosts
        transport = scheme == "https" or (scheme == "http" and loopback)

        segment =
          if Application.get_env(:a_elite_estrangeira, :island_mode, true),
            do: loopback,
            else: true

        transport and segment

      _ ->
        false
    end
  end

  def valid_url?(_url), do: false

  def dispatch(alert) when is_map(alert) do
    config = Application.get_env(:a_elite_estrangeira, __MODULE__, [])
    url = Keyword.get(config, :url) || System.get_env("SIEM_URL")
    token = Keyword.get(config, :token) || System.get_env("SIEM_TOKEN")

    cond do
      not (evidence?(alert, :collection_complete) and evidence?(alert, :analysis_verified)) ->
        Logger.warning("siem dispatch refused incomplete collection or unverified analysis")
        {:error, :phase_gate}

      url in [nil, ""] ->
        {:error, :not_configured}

      not valid_url?(url) ->
        Logger.warning("siem dispatch refused invalid destination")
        {:error, :invalid_url}

      not loopback_url?(url) and not (is_binary(token) and token != "") ->
        Logger.warning("siem dispatch refused unauthenticated destination")
        {:error, :not_configured}

      true ->
        headers =
          if is_binary(token) and token != "" do
            [{"authorization", "Bearer " <> token}]
          else
            []
          end

        body = Jason.encode!(payload(alert))

        request =
          {String.to_charlist(url),
           Enum.map(headers, fn {k, v} -> {String.to_charlist(k), String.to_charlist(v)} end),
           ~c"application/json", body}

        case :httpc.request(:post, request, [timeout: 10_000, autoredirect: false], []) do
          {:ok, {{_version, status, _phrase}, _headers, _body}} when status in 200..299 ->
            Logger.info("siem dispatch ok status=#{status}")
            :ok

          {:ok, {{_version, status, _phrase}, _headers, _body}} ->
            Logger.warning("siem dispatch rejected status=#{status}")
            {:error, {:rejected, status}}

          {:error, reason} ->
            Logger.warning("siem dispatch failed reason=#{inspect(reason)}")
            {:error, :unreachable}
        end
    end
  end

  @severity_rank %{"low" => 1, "medium" => 2, "high" => 3, "critical" => 4}
  @closed_states ["eradicated", "monitored_for_recurrence"]

  def simulate(detection, users, opts \\ [])
      when is_list(detection) and is_list(users) do
    min_rank = Map.get(@severity_rank, Keyword.get(opts, :min_severity, "medium"), 2)

    alerts =
      detection
      |> Enum.map(&normalize_alert/1)
      |> Enum.filter(fn alert ->
        Map.get(@severity_rank, alert.severity, 0) >= min_rank and
          alert.state not in @closed_states and
          not (not is_nil(alert.acknowledged_at) and alert.severity != "critical")
      end)
      |> Enum.uniq_by(fn alert ->
        {AEliteEstrangeira.Detection.DetectionLifecycle.normalize_type(alert.type),
         alert.severity, alert.state}
      end)
      |> Enum.sort_by(fn alert -> -Map.get(@severity_rank, alert.severity, 0) end)

    recipients =
      users
      |> Enum.filter(fn user -> Map.get(user, :status, "active") == "active" end)
      |> Enum.uniq_by(fn user -> Map.get(user, :id) end)

    integrity = Keyword.get(opts, :integrity)
    verification = Keyword.get(opts, :verification)
    basis = Keyword.get(opts, :basis, :input)

    blocked =
      if Keyword.get(opts, :gate, false) do
        case AEliteEstrangeira.Detection.Phases.gate(integrity, verification) do
          :ok -> nil
          {:error, reasons} -> reasons
        end
      end

    assessment =
      AEliteEstrangeira.Detection.Phases.scan_assessment(
        detection,
        integrity,
        verification,
        basis
      )

    message =
      if blocked do
        Enum.join(
          [
            "Illuminati DwB Monitoring: no alert dispatched.",
            "Dispatch is blocked until the collection is complete and the analysis is verified."
          ] ++
            Enum.map(blocked, &"Gap: #{&1}") ++
            assessment.lines ++ ["Source details are withheld by design."],
          "\n"
        )
      else
        message(alerts, assessment.lines)
      end

    deliveries =
      if alerts == [] or blocked do
        []
      else
        Enum.map(recipients, fn user ->
          %{
            user_id: Map.get(user, :id),
            user_name: Map.get(user, :name),
            channel: "whatsapp_simulation",
            status: "simulated",
            message: message
          }
        end)
      end

    %{
      mode: "simulation",
      alerts: alerts,
      recipients: length(recipients),
      deliveries: deliveries,
      message: message,
      blocked: blocked,
      assessment: assessment
    }
  end

  def message(alerts, assessment_lines \\ [])

  def message([], assessment_lines) do
    Enum.join(
      ["Illuminati DwB Monitoring: no alert above the dispatch threshold."] ++
        assessment_lines ++ ["Source details are withheld by design."],
      "\n"
    )
  end

  def message(alerts, assessment_lines) when is_list(alerts) do
    lines =
      Enum.map(alerts, fn alert ->
        "- #{alert.type}: #{alert.severity}, #{alert.files} files, #{alert.lines} lines, " <>
          "SLA #{alert.sla}, action #{alert.action}, state #{alert.state}"
      end)

    Enum.join(
      ["Illuminati DwB Monitoring alert (simulation)"] ++
        lines ++ assessment_lines ++ ["Source details are withheld by design."],
      "\n"
    )
  end

  defp normalize_alert(alert) when is_map(alert) do
    type = alert |> Map.get(:type, "Other log") |> to_string() |> String.trim()
    type = if type == "", do: "Other log", else: type

    %{severity: severity, sla: sla, action: action} =
      AEliteEstrangeira.Detection.DetectionLifecycle.for_type(type)

    %{
      type: type,
      severity: severity,
      files: count(Map.get(alert, :files)),
      lines: count(Map.get(alert, :lines)),
      sla: sla,
      action: action,
      state:
        AEliteEstrangeira.Detection.DetectionLifecycle.normalize_state(Map.get(alert, :state)),
      acknowledged_at: timestamp_or_nil(Map.get(alert, :acknowledged_at))
    }
  end

  defp evidence?(alert, key) do
    Map.get(alert, key) == true or Map.get(alert, Atom.to_string(key)) == true
  end

  defp payload_assessment(alert) do
    complete = evidence?(alert, :collection_complete)
    verified = evidence?(alert, :analysis_verified)

    AEliteEstrangeira.Detection.Phases.assessment(%{
      complete: complete,
      verified: verified,
      subject: "the listed type is present in the collected material",
      timeframe: "at the time of this dispatch",
      known: ["one detection row is listed in this payload."],
      unknown: ["file contents were not inspected; classification is by file name only."],
      gaps:
        []
        |> then(fn gaps ->
          if complete, do: gaps, else: gaps ++ ["collection integrity was not proven."]
        end)
        |> then(fn gaps ->
          if verified, do: gaps, else: gaps ++ ["analysis was not verified."]
        end)
    }).lines
  end

  defp loopback_url?(url) do
    case URI.parse(url) do
      %URI{host: host} when is_binary(host) -> String.downcase(host) in @loopback_hosts
      _ -> false
    end
  end

  defp owner(value) when is_binary(value) and value not in ["", "unassigned"] do
    %{label: "assigned", hash: sha256(value)}
  end

  defp owner(_value), do: %{label: "unassigned", hash: nil}

  defp transitions(values) when is_list(values) do
    values
    |> Enum.take(-@max_transitions)
    |> Enum.map(fn
      value when is_map(value) ->
        %{
          state:
            AEliteEstrangeira.Detection.DetectionLifecycle.normalize_state(
              Map.get(value, :state) || Map.get(value, "state")
            ),
          at: timestamp_or_nil(Map.get(value, :at) || Map.get(value, "at"))
        }

      _ ->
        %{state: "observed", at: nil}
    end)
  end

  defp transitions(_values), do: []

  defp timestamp_or_nil(value) when is_binary(value) and byte_size(value) <= 32 do
    if Regex.match?(~r/^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?(Z|[+-]\d{2}:\d{2})$/, value) do
      value
    end
  end

  defp timestamp_or_nil(_value), do: nil

  defp masked_hash(value) when is_binary(value) and value != "" do
    if Regex.match?(~r/^[0-9a-fA-F]{8,128}$/, value) do
      String.downcase(value)
    else
      sha256(value)
    end
  end

  defp masked_hash(_value), do: nil

  defp count(value) when is_integer(value), do: value |> max(0) |> min(@max_count)
  defp count(_value), do: 0

  defp sha256(value) do
    :crypto.hash(:sha256, value) |> Base.encode16(case: :lower)
  end
end
