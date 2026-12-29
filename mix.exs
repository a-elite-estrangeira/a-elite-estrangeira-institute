defmodule AEliteEstrangeira.MixProject do
  use Mix.Project

  def project do
    env = Mix.env()

    [
      app: :a_elite_estrangeira,
      version: "6.6.6",
      elixir: "~> 1.17",
      elixirc_paths: elixirc_paths(env),
      test_paths: ["test"],
      start_permanent: env == :prod,
      aliases: aliases(),
      deps: deps(),
      releases: [
        a_elite_estrangeira: [
          include_erts: true,
          include_executables_for: [:windows],
          strip_beams: true
        ]
      ],
      compilers: [:phoenix_live_view] ++ Mix.compilers(),
      listeners: [Phoenix.CodeReloader]
    ]
  end

  def application do
    [
      mod: {AEliteEstrangeira.Application, []},
      extra_applications: [:logger, :runtime_tools, :inets, :ssl]
    ]
  end

  def cli do
    [
      preferred_envs: [precommit: :test]
    ]
  end

  defp elixirc_paths(:test),
    do: ["lib", "test/support"]

  defp elixirc_paths(_), do: ["lib"]

  defp deps do
    dev = Mix.env() == :dev

    [
      {:phoenix, "~> 1.8.17"},
      {:phoenix_html, "~> 4.1"},
      {:phoenix_live_reload, "~> 1.2", only: :dev},
      {:phoenix_live_view, "~> 1.2.0"},
      {:lazy_html, ">= 0.1.0", only: :test},
      {:esbuild, "~> 0.10", runtime: dev},
      {:jason, "~> 1.2"},
      {:bandit, "~> 1.5"},
      {:rustler, "~> 0.36"},
      {:x509, "~> 0.9"}
    ]
  end

  defp aliases do
    [
      setup: ["deps.get", "assets.setup", "assets.build"],
      "assets.setup": ["esbuild.install --if-missing"],
      "assets.build": [
        "compile",
        &clean_script_assets/1,
        &copy_css_assets/1,
        "esbuild a_elite_estrangeira"
      ],
      "assets.deploy": [
        &clean_script_assets/1,
        &copy_css_assets/1,
        "esbuild a_elite_estrangeira --minify"
      ],
      precommit: ["format", "compile --warnings-as-errors", "deps.unlock --unused", "test"]
    ]
  end

  defp clean_script_assets(_) do
    target = Path.join(["priv", "static", "assets", "js"])
    File.rm_rf!(target)
    File.mkdir_p!(target)
  end

  defp copy_css_assets(_) do
    source = Path.join(["assets", "css"])
    target = Path.join(["priv", "static", "assets", "css"])
    File.rm_rf!(target)
    File.mkdir_p!(target)

    for path <- Path.wildcard(Path.join(source, "*.css")) do
      File.cp!(path, Path.join(target, Path.basename(path)))
    end
  end
end
