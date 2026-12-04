defmodule Admin.Application do
  # See https://hexdocs.pm/elixir/Application.html
  # for more information on OTP Applications
  @moduledoc false

  use Application
  require Logger

  alias AdminWeb.CoreApi.Proxy

  @impl true
  def start(_type, _args) do
    # Set up OpenTelemetry instrumentation
    # for Bandit (Phoenix 1.7+)
    OpentelemetryBandit.setup()
    OpentelemetryPhoenix.setup(adapter: :bandit)
    Admin.OpentelemetryEcto.setup([:admin, :repo], db_statement: :enabled)
    # Optional: Set up Oban instrumentation
    # OpentelemetryOban.setup()

    # Attach a default logger to Oban to get log output
    # :ok = Oban.Telemetry.attach_default_logger()

    # emmit a log event to see which version is running
    Logger.info("Running Graasp version: #{Application.spec(:admin, :vsn)}")

    children =
      List.flatten([
        AdminWeb.Telemetry,
        Admin.Repo,
        {DNSCluster, query: Application.get_env(:admin, :dns_cluster_query) || :ignore},
        {Oban, Application.fetch_env!(:admin, Oban)},
        {Phoenix.PubSub, name: Admin.PubSub},
        {Admin.SignedUrlCache, []},
        # runs chatbot OpenAI streaming requests outside the LiveView process
        # (see Admin.Chatbot.OpenAI), so a crash there doesn't take the LiveView down
        {Task.Supervisor, name: Admin.TaskSupervisor},
        # own Finch pool for OpenAI requests (see Admin.Chatbot.OpenAI), instead
        # of relying on openai_ex's default `OpenaiEx.Finch` pool, which has no
        # idle-connection tuning: a pooled connection that OpenAI's edge closed
        # after a period of inactivity would otherwise sit in the pool looking
        # healthy until the next request tried to reuse it and got a
        # "Connection closed." error. `pool_max_idle_time` proactively recycles
        # idle connections well before that can happen.
        {Finch, name: Admin.Chatbot.Finch, pools: %{default: [pool_max_idle_time: 30_000]}},
        # the pools the `/api` proxy sends requests to core on (see AdminWeb.CoreApi.Proxy)
        Proxy.child_specs(),
        # Start to serve requests, typically the last entry
        AdminWeb.Endpoint,

        # Start the ETS-backed event counter
        Admin.Analytics.EventStore
      ])

    Logger.add_handlers(:admin)

    # See https://hexdocs.pm/elixir/Supervisor.html
    # for other strategies and supported options
    opts = [strategy: :one_for_one, name: Admin.Supervisor]
    Supervisor.start_link(children, opts)
  end

  # Tell Phoenix to update the endpoint configuration
  # whenever the application is updated.
  @impl true
  def config_change(changed, _new, removed) do
    AdminWeb.Endpoint.config_change(changed, removed)
    :ok
  end
end
