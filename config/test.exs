import Config

# Configure your database
#
# The MIX_TEST_PARTITION environment variable can be used
# to provide built-in test partitioning in CI environment.
# Run `mix help test` for more information.
config :skillpath, Skillpath.Repo,
  database: Path.expand("../skillpath_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :skillpath, SkillpathWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "eo86/TgDL7yA1YoOZq8B56qDqXUP7od1nqbqoA+3FeZ63UkcJPO/LFGp2iyyfeNL",
  server: false

# In test we don't send emails
config :skillpath, Skillpath.Mailer, adapter: Swoosh.Adapters.Test

# Disable swoosh api client as it is only required for production adapters
config :swoosh, :api_client, false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true

# Sort query params output of verified routes for robust url comparisons
config :phoenix,
  sort_verified_routes_query_params: true

# Tests never reach the real API: the agent feature uses the fake adapter,
# and the Anthropic adapter's own tests go through Req.Test.
config :skillpath, :llm_adapter, Skillpath.LLM.Fake

# Each guard test starts its own guard; other calls skip it, so async
# tests cannot open a breaker for each other.
config :skillpath, :llm_guard, nil
config :skillpath, :llm_fault_delay_ms, 0
config :skillpath, :chaos_controls, true

config :skillpath, Skillpath.LLM.Anthropic,
  api_key: "test-key",
  retry_delay_ms: 0,
  req_options: [plug: {Req.Test, Skillpath.LLM.Anthropic}]
