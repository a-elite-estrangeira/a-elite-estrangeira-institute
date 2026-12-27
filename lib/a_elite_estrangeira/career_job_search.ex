defmodule AEliteEstrangeira.CareerJobSearch do
  @moduledoc false

  @terms [
    "elixir",
    "phoenix",
    "rust",
    "surface automation",
    "automation",
    "security",
    "detection",
    "siem",
    "technical leadership",
    "remote"
  ]

  @filter_values %{
    "date_posted" => ~w(any_time past_24_hours past_week past_month),
    "experience_level" => ~w(entry_level senior manager director executive),
    "job_type" => ~w(full_time part_time contract internship volunteer),
    "remote" => ~w(on_site remote hybrid),
    "sort_by" => ~w(most_relevant most_recent)
  }

  @phases ~w(all configure_filters search collect apply)

  def terms, do: @terms
  def phases, do: @phases
  def filter_values, do: @filter_values

  def default_config do
    %{
      "query" => "Elixir Phoenix developer remote",
      "location" => "Brazil",
      "filters" => %{
        "date_posted" => "past_month",
        "experience_level" => ["senior"],
        "job_type" => ["full_time", "contract"],
        "remote" => ["remote", "hybrid"],
        "easy_apply" => true,
        "sort_by" => "most_recent"
      },
      "limit" => 25,
      "terms" => @terms,
      "phase" => "all",
      "apply" => true,
      "max_applications" => 10
    }
  end

  def config(params \\ %{})

  def config(params) when is_map(params) do
    merged =
      default_config()
      |> Map.merge(
        Map.take(params, ["query", "location", "limit", "phase", "apply", "max_applications"])
      )
      |> Map.put("filters", merge_filters(params["filters"]))

    validate(merged)
  end

  def config(_params), do: {:error, "job search config must be an object"}

  defp merge_filters(nil), do: default_config()["filters"]

  defp merge_filters(filters) when is_map(filters) do
    Map.merge(default_config()["filters"], filters)
  end

  defp merge_filters(_filters), do: :invalid

  def validate(config) when is_map(config) do
    with :ok <- validate_keys(config),
         :ok <- validate_text(config["query"], "query", 120, true),
         :ok <- validate_text(config["location"] || "", "location", 80, false),
         :ok <- validate_integer(config["limit"] || 25, "limit", 1, 50),
         :ok <- validate_integer(config["max_applications"] || 10, "max_applications", 1, 10),
         :ok <- validate_phase(config["phase"] || "all"),
         :ok <- validate_boolean(config["apply"] || false, "apply"),
         :ok <- validate_terms(config["terms"] || @terms),
         :ok <- validate_filters(config["filters"] || %{}) do
      {:ok,
       %{
         "query" => String.trim(config["query"]),
         "location" => String.trim(config["location"] || ""),
         "filters" => normalize_filters(config),
         "limit" => config["limit"] || 25,
         "terms" => Enum.map(config["terms"] || @terms, &String.downcase(String.trim(&1))),
         "phase" => config["phase"] || "all",
         "apply" => config["apply"] || false,
         "max_applications" => config["max_applications"] || 10
       }}
    end
  end

  def validate(_config), do: {:error, "job search config must be an object"}

  defp normalize_filters(config) do
    filters = config["filters"] || %{}

    if config["apply"] == true and not Map.has_key?(filters, "easy_apply") do
      Map.put(filters, "easy_apply", true)
    else
      filters
    end
  end

  defp validate_keys(config) do
    allowed = ~w(query location filters limit terms phase apply max_applications)

    case Map.keys(config) -- allowed do
      [] -> :ok
      unknown -> {:error, "job search keys not allowed: #{Enum.join(Enum.sort(unknown), ", ")}"}
    end
  end

  defp validate_text(value, name, limit, required) do
    cond do
      not is_binary(value) -> {:error, "job search #{name} must be a string"}
      required and String.trim(value) == "" -> {:error, "job search #{name} must not be empty"}
      String.length(value) > limit -> {:error, "job search #{name} is too long"}
      String.contains?(value, ["\n", "\r", <<0>>]) -> {:error, "job search #{name} is invalid"}
      true -> :ok
    end
  end

  defp validate_integer(value, name, low, high) do
    if is_integer(value) and value >= low and value <= high do
      :ok
    else
      {:error, "job search #{name} must be an integer #{low}-#{high}"}
    end
  end

  defp validate_phase(phase) when phase in @phases, do: :ok

  defp validate_phase(_phase),
    do: {:error, "job search phase must be one of #{Enum.join(@phases, ", ")}"}

  defp validate_boolean(value, _name) when is_boolean(value), do: :ok
  defp validate_boolean(_value, name), do: {:error, "job search #{name} must be a boolean"}

  defp validate_terms(terms) when is_list(terms) and length(terms) >= 1 and length(terms) <= 24 do
    if Enum.all?(terms, &(is_binary(&1) and String.trim(&1) != "" and String.length(&1) <= 40)) do
      :ok
    else
      {:error, "job search terms must be strings of 1-40 chars"}
    end
  end

  defp validate_terms(_terms), do: {:error, "job search terms must be a list of 1-24 terms"}

  defp validate_filters(:invalid), do: {:error, "job search filters must be an object"}

  defp validate_filters(filters) when is_map(filters) do
    allowed = Map.keys(@filter_values) ++ ["easy_apply", "under_10_applicants"]

    case Map.keys(filters) -- allowed do
      [] ->
        validate_filter_values(filters)

      unknown ->
        {:error, "job search filters not allowed: #{Enum.join(Enum.sort(unknown), ", ")}"}
    end
  end

  defp validate_filters(_filters), do: {:error, "job search filters must be an object"}

  defp validate_filter_values(filters) do
    Enum.reduce_while(filters, :ok, fn {key, value}, :ok ->
      case validate_filter_value(key, value) do
        :ok -> {:cont, :ok}
        error -> {:halt, error}
      end
    end)
  end

  defp validate_filter_value(key, value) when key in ["date_posted", "sort_by"] do
    if value in @filter_values[key] do
      :ok
    else
      {:error, "job search filter #{key} must be one of #{Enum.join(@filter_values[key], ", ")}"}
    end
  end

  defp validate_filter_value(key, value) when key in ["easy_apply", "under_10_applicants"] do
    validate_boolean(value, "filter #{key}")
  end

  defp validate_filter_value(key, value) when is_list(value) do
    values = @filter_values[key]

    if length(value) <= length(values) and Enum.all?(value, &(&1 in values)) and
         length(Enum.uniq(value)) == length(value) do
      :ok
    else
      {:error, "job search filter #{key} must be a list drawn from #{Enum.join(values, ", ")}"}
    end
  end

  defp validate_filter_value(key, _value) do
    {:error,
     "job search filter #{key} must be a list drawn from #{Enum.join(@filter_values[key], ", ")}"}
  end

  def parse_job_cards(names) when is_list(names) do
    {button_cards, rest} =
      Enum.reduce(names, {[], []}, fn name, {cards, rest} ->
        case parse_card_button(name) do
          nil -> {cards, rest ++ [name]}
          card -> {cards ++ [card], rest}
        end
      end)

    (button_cards ++ parse_segments(rest))
    |> Enum.uniq_by(&{String.downcase(&1.title), String.downcase(&1.company)})
  end

  def parse_job_cards(_names), do: []

  @card_button ~r/^(.+?)\s+Dismiss\s+.+?\s+job\s+Posted\s+(.+)$/i
  @posted ~r/^(\d+\s*(?:minute|hour|day|week|month)s?\s+ago|just now|reposted\b[^·]*)/i
  @workplace ~r/\((Remote|Hybrid|On-site|Remoto|Híbrido|Presencial)\)\s*$/i
  @known_places [
    "são paulo",
    "rio de janeiro",
    "belo horizonte",
    "porto alegre",
    "new york",
    "san francisco",
    "los angeles",
    "buenos aires",
    "mexico city",
    "santa catarina",
    "rio grande do sul",
    "minas gerais",
    "distrito federal"
  ]
  @title_keywords ~w(engineer developer manager architect lead specialist analyst designer scientist consultant administrator programmer devops sre full-stack fullstack backend back-end frontend front-end software)
  @title_prefix ~w(senior sênior junior júnior pleno staff principal lead head software backend back-end frontend front-end full-stack fullstack platform data security cloud elixir phoenix rust python java react node devops site reliability systems network application product technical engineering)

  defp parse_card_button(name) when is_binary(name) do
    case Regex.run(@card_button, String.trim(name)) do
      [_, head, tail] ->
        verified = String.contains?(String.downcase(head), "(verified job)")

        head =
          head
          |> String.replace(~r/\(Verified job\)/i, "")
          |> String.replace(~r/\s+/, " ")
          |> String.trim()

        {title, company} = split_title_company(head)
        {company, location} = strip_location(company)
        {title, location} = if location == "", do: strip_location(title), else: {title, location}

        posted =
          case Regex.run(@posted, String.trim(tail)) do
            [_, value] -> String.trim(value)
            _ -> ""
          end

        %{
          title: title,
          company: company,
          location: location,
          posted: posted,
          easy_apply: String.contains?(String.downcase(tail), "easy apply"),
          applied: Regex.match?(~r/\bapplied\b/i, tail),
          verified: verified
        }

      _ ->
        nil
    end
  end

  defp parse_card_button(_name), do: nil

  defp split_title_company(head) do
    tokens = String.split(head)

    keyword =
      Enum.find_index(tokens, &(String.downcase(String.trim(&1, "(),")) in @title_keywords))

    if is_nil(keyword) do
      {head, ""}
    else
      start = title_start(tokens, keyword)

      if start > 0 do
        {tokens |> Enum.drop(start) |> Enum.join(" "),
         tokens |> Enum.take(start) |> Enum.join(" ")}
      else
        finish = title_end(tokens, keyword + 1)

        {tokens |> Enum.take(finish) |> Enum.join(" "),
         tokens |> Enum.drop(finish) |> Enum.join(" ")}
      end
    end
  end

  defp title_start(_tokens, 0), do: 0

  defp title_start(tokens, start) do
    previous = Enum.at(tokens, start - 1)
    clean = previous |> String.trim("(),") |> String.downcase()

    if clean in @title_prefix or String.contains?(previous, "+") do
      title_start(tokens, start - 1)
    else
      start
    end
  end

  defp title_end(tokens, finish) when finish >= length(tokens), do: finish

  defp title_end(tokens, finish) do
    token = Enum.at(tokens, finish)
    clean = token |> String.trim("(),") |> String.downcase()
    continuation = @title_prefix ++ ~w(engineer developer manager architect i ii iii iv aws)

    if String.starts_with?(token, "(") or clean in continuation or
         String.contains?(token, "+") or String.ends_with?(token, ",") do
      title_end(tokens, finish + 1)
    else
      finish
    end
  end

  defp strip_location(text) do
    case Regex.run(@workplace, text) do
      [workplace, _] ->
        words =
          text
          |> String.replace(@workplace, "")
          |> String.trim()
          |> String.split()

        if length(words) <= 1 do
          {text, ""}
        else
          start = location_start(words)
          kept = words |> Enum.take(start) |> Enum.join(" ")
          location = (words |> Enum.drop(start) |> Enum.join(" ")) <> " " <> workplace
          {kept, location}
        end

      _ ->
        {text, ""}
    end
  end

  defp location_start(words) do
    comma = Enum.find_index(words, &String.ends_with?(&1, ","))

    cond do
      not is_nil(comma) ->
        max(1, comma - 1)

      length(words) >= 4 and
          (words |> Enum.take(-3) |> Enum.join(" ") |> String.downcase()) in @known_places ->
        length(words) - 3

      length(words) >= 3 and
          (words |> Enum.take(-2) |> Enum.join(" ") |> String.downcase()) in @known_places ->
        length(words) - 2

      true ->
        length(words) - 1
    end
  end

  @chrome ~w(jobs search apply save share next back review done dismiss close promoted)
  @chrome_phrases [
    "all filters",
    "todos os filtros",
    "easy apply",
    "candidatura simplificada",
    "submit application",
    "enviar candidatura",
    "date posted",
    "data de publicação",
    "experience level",
    "nível de experiência",
    "job type",
    "tipo de vaga",
    "sort by",
    "ordenar por",
    "most relevant",
    "mais relevantes",
    "most recent",
    "mais recentes",
    "show results",
    "exibir resultados",
    "clear all",
    "limpar tudo",
    "application sent",
    "candidatura enviada",
    "describe the job you want",
    "jobs filters",
    "sign in",
    "log in",
    "checkpoint",
    "security checkpoint"
  ]

  defp parse_segments(names) do
    segments =
      names
      |> Enum.flat_map(fn name ->
        name
        |> to_string()
        |> String.split(~r/[\n\r]+|\s+·\s+|\s+\|\s+/)
        |> Enum.map(&String.trim(&1, " \t-–—"))
        |> Enum.reject(&(&1 == ""))
      end)
      |> Enum.dedup()

    {cards, current} =
      Enum.reduce(segments, {[], nil}, fn segment, {cards, current} ->
        segment_step(segment, cards, current)
      end)

    flush_card(cards, current)
  end

  defp segment_step(segment, cards, current) do
    lowered = String.downcase(segment)

    cond do
      lowered in ["remote", "remoto", "hybrid", "híbrido", "on-site", "presencial"] ->
        if current && current.location == "" do
          {cards, %{current | location: segment}}
        else
          {cards, current}
        end

      lowered in ["easy apply", "candidatura simplificada"] ->
        if current, do: {cards, %{current | easy_apply: true}}, else: {cards, current}

      lowered in @chrome or lowered in @chrome_phrases or
        String.starts_with?(lowered, "filter by ") or
          String.starts_with?(lowered, "location ") ->
        if current && current.company != "" do
          {flush_card(cards, current), nil}
        else
          {cards, current}
        end

      String.length(segment) > 160 or
          Regex.match?(~r/[\d][\d.,]*\s*(results|resultados)\b/i, segment) ->
        {cards, current}

      lowered in ["applied", "candidatura realizada"] ->
        if current, do: {cards, %{current | applied: true}}, else: {cards, current}

      Regex.match?(
        ~r/^(\d+\s*(minute|hour|day|week|month)s?\s+ago|just now|reposted\b.*|há\s+.+|agora mesmo)$/i,
        segment
      ) ->
        if current && current.posted == "" do
          {cards, %{current | posted: segment}}
        else
          {cards, current}
        end

      is_nil(current) ->
        {cards, start_card(segment)}

      current.company == "" and not location?(segment) ->
        {cards, %{current | company: segment}}

      current.location == "" and location?(segment) ->
        {cards, %{current | location: segment}}

      current.company != "" ->
        {flush_card(cards, current), start_card(segment)}

      true ->
        {cards, %{current | company: segment}}
    end
  end

  defp start_card(segment) do
    card = %{
      title: segment,
      company: "",
      location: "",
      posted: "",
      easy_apply: false,
      applied: false,
      verified: false
    }

    case Regex.run(~r/^(.{3,80}?)\s+at\s+(.{2,60})$/, segment) do
      [_, title, company] ->
        if location?(segment) do
          card
        else
          %{card | title: String.trim(title), company: String.trim(company)}
        end

      _ ->
        card
    end
  end

  defp flush_card(cards, nil), do: cards

  defp flush_card(cards, current) do
    if current.title != "" and
         (current.company != "" or current.location != "" or current.posted != "" or
            current.easy_apply) do
      cards ++ [current]
    else
      cards
    end
  end

  defp location?(text) do
    lowered = String.downcase(text)

    lowered in ["remote", "hybrid", "on-site", "remoto", "híbrido", "presencial"] or
      String.contains?(lowered, [
        "(remote)",
        "(hybrid)",
        "(on-site)",
        "(remoto)",
        "(híbrido)",
        "(presencial)"
      ]) or
      (String.contains?(text, ",") and String.length(text) <= 60 and
         Regex.match?(~r/,\s*[A-Z]{2}\b/, text))
  end

  def match_job(job, terms \\ @terms)

  def match_job(job, terms) when is_map(job) do
    text =
      [
        job[:title] || job["title"],
        job[:company] || job["company"],
        job[:location] || job["location"]
      ]
      |> Enum.map(&to_string(&1 || ""))
      |> Enum.join(" ")
      |> String.downcase()

    match_text(text, terms)
  end

  def match_job(title, terms) when is_binary(title) do
    match_text(String.downcase(title), terms)
  end

  defp match_text(text, terms) do
    matched =
      terms
      |> Enum.map(&String.downcase(String.trim(to_string(&1))))
      |> Enum.reject(&(&1 == ""))
      |> Enum.uniq()
      |> Enum.filter(fn term ->
        if String.contains?(term, " ") do
          String.contains?(text, term)
        else
          Regex.match?(
            Regex.compile!("(?<![a-z0-9])" <> Regex.escape(term) <> "(?![a-z0-9])"),
            text
          )
        end
      end)

    total = terms |> Enum.reject(&(String.trim(to_string(&1)) == "")) |> length()

    %{
      score: length(matched),
      matched_terms: matched,
      ratio: if(total > 0, do: Float.round(length(matched) / total, 3), else: 0.0)
    }
  end

  def rank_jobs(jobs, terms \\ @terms, limit \\ 25) do
    jobs
    |> Enum.with_index()
    |> Enum.map(fn {job, position} ->
      match = match_job(job, terms)

      {position,
       Map.merge(job, %{
         match_score: match.score,
         matched_terms: match.matched_terms,
         match_ratio: match.ratio
       })}
    end)
    |> Enum.sort_by(fn {position, job} -> {-job.match_score, position} end)
    |> Enum.take(limit)
    |> Enum.map(&elem(&1, 1))
  end
end
