# This file is responsible for configuring your application
# and its dependencies with the aid of the Config module.
#
# This configuration file is loaded before any dependency and
# is restricted to this project.

# General application configuration
import Config

config :skillpath,
  ecto_repos: [Skillpath.Repo],
  generators: [timestamp_type: :utc_datetime]

# The language model behind the agent feature (see Skillpath.LLM). The
# key and model are read from the environment in config/runtime.exs.
config :skillpath, :llm_adapter, Skillpath.LLM.Anthropic

# The circuit breaker around the model (see Skillpath.LLM.Guard): it opens
# after `threshold` service failures in a row and probes again after
# `cooldown_ms`. The fault-injection controls on the page are off unless
# an environment turns them on.
config :skillpath, Skillpath.LLM.Guard, threshold: 3, cooldown_ms: 20_000
config :skillpath, :chaos_controls, false

# Configure the endpoint
config :skillpath, SkillpathWeb.Endpoint,
  url: [host: "localhost"],
  adapter: Bandit.PhoenixAdapter,
  render_errors: [
    formats: [html: SkillpathWeb.ErrorHTML, json: SkillpathWeb.ErrorJSON],
    layout: false
  ],
  pubsub_server: Skillpath.PubSub,
  live_view: [signing_salt: "7DM5Ruzw"]

# Configure LiveView
config :phoenix_live_view,
  # the attribute set on all root tags. Used for Phoenix.LiveView.ColocatedCSS.
  root_tag_attribute: "phx-r"

# Configure the mailer
#
# By default it uses the "Local" adapter which stores the emails
# locally. You can see the emails in your browser, at "/dev/mailbox".
#
# For production it's recommended to configure a different adapter
# at the `config/runtime.exs`.
config :skillpath, Skillpath.Mailer, adapter: Swoosh.Adapters.Local

# Configure esbuild (the version is required)
config :esbuild,
  version: "0.25.4",
  skillpath: [
    args:
      ~w(js/app.js --bundle --target=es2022 --outdir=../priv/static/assets/js --external:/fonts/* --external:/images/* --alias:@=.),
    cd: Path.expand("../assets", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure tailwind (the version is required)
config :tailwind,
  version: "4.3.3",
  skillpath: [
    args: ~w(
      --input=assets/css/app.css
      --output=priv/static/assets/css/app.css
    ),
    cd: Path.expand("..", __DIR__),
    env: %{"NODE_PATH" => [Path.expand("../deps", __DIR__), Mix.Project.build_path()]}
  ]

# Configure Elixir's Logger
config :logger, :default_formatter,
  format: "$time $metadata[$level] $message\n",
  metadata: [:request_id]

# Use Jason for JSON parsing in Phoenix
config :phoenix, :json_library, Jason

# Import environment specific config. This must remain at the bottom
# of this file so it overrides the configuration defined above.
import_config "#{config_env()}.exs"
