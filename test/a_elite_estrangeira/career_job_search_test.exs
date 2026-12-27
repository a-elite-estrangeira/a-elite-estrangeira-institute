defmodule AEliteEstrangeira.CareerJobSearchTest do
  use ExUnit.Case, async: true

  alias AEliteEstrangeira.CareerJobSearch

  test "default config derives from the resume profile with easy apply on" do
    assert {:ok, config} = CareerJobSearch.config()
    assert config["query"] == "Elixir Phoenix developer remote"
    assert config["location"] == "Brazil"
    assert config["filters"]["easy_apply"] == true
    assert config["filters"]["remote"] == ["remote", "hybrid"]
    assert config["filters"]["experience_level"] == ["senior"]
    assert config["filters"]["date_posted"] == "past_month"
    assert config["apply"] == true
    assert config["max_applications"] == 10
    assert "elixir" in config["terms"]
    assert "siem" in config["terms"]
  end

  test "config validation rejects values outside the allowlist" do
    assert {:error, _} = CareerJobSearch.config(%{"limit" => 51})
    assert {:error, _} = CareerJobSearch.config(%{"max_applications" => 11})
    assert {:error, _} = CareerJobSearch.config(%{"phase" => "submit_all"})
    assert {:error, _} = CareerJobSearch.config(%{"filters" => %{"salary" => "high"}})
    assert {:error, _} = CareerJobSearch.config(%{"filters" => %{"remote" => ["moon"]}})
    assert {:error, _} = CareerJobSearch.config(%{"query" => ""})
    assert {:ok, config} = CareerJobSearch.config(%{"apply" => false, "limit" => 5})
    assert config["apply"] == false
    assert config["limit"] == 5
  end

  test "parses real card button names" do
    cards =
      CareerJobSearch.parse_job_cards([
        "Backend Engineer (Elixir) (Verified job) BairesDev Brazil (Remote) Dismiss Backend Engineer (Elixir) job Posted 3 weeks ago",
        "Senior Elixir Engineer (Verified job) BairesDev Brazil (Remote) Dismiss Senior Elixir Engineer job Posted 4 days ago · Be an early applicant",
        "Full-Stack Elixir+React BairesDev Brazil (Remote) Dismiss Full-Stack Elixir+React job Posted 2 weeks ago",
        "Software Engineer Sênior Creditas São Paulo (Remote) Dismiss Software Engineer Sênior job Posted 1 week ago · Easy Apply",
        "22 results",
        "All filters"
      ])

    assert Enum.map(cards, &{&1.title, &1.company, &1.location}) == [
             {"Backend Engineer (Elixir)", "BairesDev", "Brazil (Remote)"},
             {"Senior Elixir Engineer", "BairesDev", "Brazil (Remote)"},
             {"Full-Stack Elixir+React", "BairesDev", "Brazil (Remote)"},
             {"Software Engineer Sênior", "Creditas", "São Paulo (Remote)"}
           ]

    assert hd(cards).verified
    assert List.last(cards).easy_apply
    assert List.last(cards).posted == "1 week ago"
  end

  test "match and rank by profile terms" do
    jobs = [
      %{title: "Product Manager", company: "Gamma", location: "Brazil (Remote)"},
      %{title: "Senior Elixir Phoenix Engineer", company: "Acme", location: "Brazil (Remote)"}
    ]

    ranked = CareerJobSearch.rank_jobs(jobs)
    assert hd(ranked).company == "Acme"
    assert hd(ranked).match_score == 3
    assert hd(ranked).matched_terms == ["elixir", "phoenix", "remote"]
  end
end
