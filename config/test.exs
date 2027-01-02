import Config

config :lanternhall, Lanternhall.Repo,
  database: Path.expand("../lanternhall_test.db", __DIR__),
  pool_size: 5,
  pool: Ecto.Adapters.SQL.Sandbox

config :lanternhall, LanternhallWeb.Endpoint,
  url: [host: "localhost", port: 4002],
  http: [port: 4002],
  check_origin: ["//localhost:4002"],
  secret_key_base: String.pad_trailing("fake-test-secret-key-base", 64, "-"),
  server: true

config :lanternhall, Lanternhall.Platform.Vault,
  key: String.pad_trailing("fake-test-vault-key", 32, "-")

config :lanternhall, fixture_routes: true

config :lanternhall, Oban, testing: :manual

config :lanternhall, Lanternhall.Platform.HTTP, plug: {Req.Test, Lanternhall.Platform.HTTP}

config :phoenix_test,
  otp_app: :lanternhall,
  playwright: [browser: :chromium, timeout: to_timeout(second: 10)]

config :logger, level: :warning

config :phoenix, :plug_init_mode, :runtime

config :phoenix_live_view,
  enable_expensive_runtime_checks: true

config :phoenix,
  sort_verified_routes_query_params: true
