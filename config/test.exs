import Config

# We don't run a server during test. If one is required,
# you can enable the server option below.
config :simulation, SimulationWeb.Endpoint,
  http: [ip: {127, 0, 0, 1}, port: 4002],
  secret_key_base: "ctB8xfgjj1ml/+7uhjyvU07pTPhM4+WRG1IuNjy7KIZy2H9xbC7EE0VX51ZpIbOb",
  server: false

# Print only warnings and errors during test
config :logger, level: :warning

# Initialize plugs at runtime for faster test compilation
config :phoenix, :plug_init_mode, :runtime

# Enable helpful, but potentially expensive runtime checks
config :phoenix_live_view,
  enable_expensive_runtime_checks: true
