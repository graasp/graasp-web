# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :admin, Oban,
  plugins: [
    # retain jobs for 7 days
    {Oban.Plugins.Pruner, max_age: 60 * 60 * 24 * 7},
    # rescue orphan jobs after 2h
    {Oban.Plugins.Lifeline, rescue_after: :timer.hours(2)},
    # periodic jobs
    {Oban.Plugins.Cron,
     crontab: [
       {"0 1 * * *", Admin.TrashCleanupWorker, max_attempts: 1},
       {"*/30 * * * *", Admin.FolderExports.CleanupWorker}
     ]}
  ],
  engine: Oban.Engines.Basic,
  notifier: Oban.Notifiers.Postgres,
  # exports have a low concurrency so that they can not starve the other jobs
  queues: [default: 10, mailing: 2, trash_schedule: 1, exports: 2],
  repo: Admin.Repo

config :admin, :scopes,
  user: [
    default: true,
    module: Admin.Accounts.Scope,
    assign_key: :current_scope,
    access_path: [:user, :id],
    schema_key: :user_id,
    schema_type: :id,
    schema_table: :users,
    test_data_fixture: Admin.AccountsFixtures,
    test_setup_helper: :register_and_log_in_user
  ]

config :admin,
  ecto_repos: [Admin.Repo],
  generators: [timestamp_type: :utc_datetime]

config :admin, Admin.Repo,
  # Use UUID for primary keys in migrations
  migration_primary_key: [type: :binary_id],
  # Use `created_at` instead of `inserted_at`
  migration_timestamps: [
    type: :utc_datetime,
    inserted_at: :created_at
  ],
  types: Admin.PostgresTypes,
  parameters: [application_name: "admin_phoenix"]

# Configure Gettext
config :gettext, default_locale: "en"

# Configure CLDR
config :ex_cldr,
  default_locale: "en",
  default_backend: Admin.Cldr

# Configures the endpoint
config :admin, AdminWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: AdminWeb.ErrorHTML, json: AdminWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Admin.PubSub,
  live_view: [signing_salt: "OIkFGRPd"]

# Configures the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :admin, Admin.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  admin: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.1.10",
  admin: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__)
  ]

# Configures Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Pin ex_aws to Jason, our only JSON library (Poison is not a dependency)
config :ex_aws, json_codec: Jason

# Ash domain layer over core's tables (ADR 0003)
config :admin, ash_domains: [Admin.Core.Items, Admin.Core.Memberships, Admin.Core.Members]

# ltree `@>` as `ancestor_or_self(ancestor, descendant)` in Ash expressions;
# changing this list recompiles the `ash` dependency
config :ash, custom_expressions: [Admin.Core.Expressions.AncestorOrSelf]

# These enable behaviors that will become the default in the next major version
# of Ash, as `mix ash.install` sets them. See
# https://hexdocs.pm/ash/backwards-compatibility-config.html
config :ash,
  allow_forbidden_field_for_relationships_by_default: true,
  include_embedded_source_by_default?: false,
  show_keysets_for_all_actions?: false,
  default_page_type: :keyset,
  policies: [no_filter_static_forbidden_reads?: false],
  keep_read_action_loads_when_loading?: false,
  default_actions_require_atomic?: true,
  read_action_after_action_hooks_in_order?: true,
  bulk_actions_default_to_errors?: true,
  transaction_rollback_on_error?: true,
  redact_sensitive_values_in_errors?: true,
  # Postgres counts `varchar(n)` in characters
  default_string_length_count: :codepoints,
  infer_generic_action_reactors?: false,
  many_to_many_destroy_destination_on_match?: true

# Open telemetry configuration
config :opentelemetry, span_processor: {Sentry.OpenTelemetry.SpanProcessor, []}
config :opentelemetry, sampler: {Sentry.OpenTelemetry.Sampler, []}

# configure the default backend to use EXLA as it supports the widest CPU and GPU platforms
config :nx, default_backend: EXLA.Backend

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
