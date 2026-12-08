defmodule Skillpath.Application do
  # See https://elixir.hexdocs.pm/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application

  @impl true
  def start(_type, _args) do
    :ok = Skillpath.Graph.load!()

    children = [
      SkillpathWeb.Telemetry,
      Skillpath.Repo,
      {Ecto.Migrator,
       repos: Application.fetch_env!(:skillpath, :ecto_repos), skip: skip_migrations?()},
      {DNSCluster, query: Application.get_env(:skillpath, :dns_cluster_query) || :ignore},
      {Phoenix.PubSub, name: Skillpath.PubSub},
      {Skillpath.LLM.Guard, guard_opts()},
      # Start to serve requests, typically the last entry
      SkillpathWeb.Endpoint
    ]

    # See https://elixir.hexdocs.pm/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Skillpath.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    SkillpathWeb.Endpoint.config_change(changed, removed)
    :ok
  end

  defp guard_opts do
    fault = Skillpath.LLM.parse_fault(Application.get_env(:skillpath, :llm_simulate_failure))
    [fault: fault] ++ Application.get_env(:skillpath, Skillpath.LLM.Guard, [])
  end

  defp skip_migrations? do
    # By default, sqlite migrations are run when using a release
    System.get_env("RELEASE_NAME") == nil
  end
end
