defmodule Lanternhall.ApplicationTest do
  use ExUnit.Case, async: true

  alias Ecto.Adapters.SQLite3
  alias Exqlite.Sqlite3, as: Driver
  alias Lanternhall.Fixtures.Features.Worker
  alias Lanternhall.Platform.CallLog.PruneWorker
  alias Lanternhall.Platform.Uptime

  @moduletag :tmp_dir

  @config_dir Path.expand("../../config", __DIR__)
  @boot_timeout :timer.seconds(30)

  test "booted from a release, the app migrates its database", %{tmp_dir: tmp_dir} do
    peer = boot(tmp_dir, [{~c"RELEASE_NAME", ~c"lanternhall"}])

    assert migrated?(peer)
  end

  test "booted outside a release, the app leaves its database unmigrated, and Oban stops the boot",
       %{tmp_dir: tmp_dir} do
    {_peer, {:error, {:lanternhall, reason}}} = start(tmp_dir, [])

    assert inspect(reason) =~ "Oban migrations have not been run"
    assert table_count(tmp_dir) == 0
  end

  test "booted from a release, Oban runs on SQLite with the cron entries of the enabled features",
       %{tmp_dir: tmp_dir} do
    peer = boot(tmp_dir, [{~c"RELEASE_NAME", ~c"lanternhall"}], [{Oban, testing: :disabled}])

    oban = :peer.call(peer, Oban, :config, [])
    services = Map.new(oban.plugins)

    assert oban.engine == Oban.Engines.Lite
    assert oban.repo == Lanternhall.Repo

    assert services[Oban.Cron][:crontab] == [
             {"15 3 * * *", PruneWorker},
             {"@daily", Worker, args: %{level: 1}}
           ]

    assert Enum.sort(Map.keys(services)) == [Oban.Cron, Oban.Lifeline, Oban.Pruner]
  end

  test "booted from a release, Oban reads the cron entries in the time zone of the install",
       %{tmp_dir: tmp_dir} do
    peer = boot(tmp_dir, [{~c"RELEASE_NAME", ~c"lanternhall"}], [{Oban, testing: :disabled}])

    oban = :peer.call(peer, Oban, :config, [])
    install = :peer.call(peer, Lanternhall.Platform.Config, :get, [])

    assert install.time_zone == "America/New_York"
    assert Map.new(oban.plugins)[Oban.Cron][:timezone] == "America/New_York"
  end

  test "booted from a release, Oban runs the jobs of the default queue one at a time",
       %{tmp_dir: tmp_dir} do
    peer = boot(tmp_dir, [{~c"RELEASE_NAME", ~c"lanternhall"}], [{Oban, testing: :disabled}])

    assert :peer.call(peer, Oban, :config, []).queues == [default: [limit: 1]]
    assert %{limit: 1, paused: false} = :peer.call(peer, Oban, :check_queue, [[queue: :default]])
  end

  test "boot marks the uptime's start on the wall clock", %{tmp_dir: tmp_dir} do
    before_boot = DateTime.utc_now()
    peer = boot(tmp_dir, [{~c"RELEASE_NAME", ~c"lanternhall"}])
    after_boot = DateTime.utc_now()

    started_at = :peer.call(peer, Uptime, :started_at, [])

    refute DateTime.before?(started_at, before_boot)
    refute DateTime.after?(started_at, after_boot)
  end

  defp boot(tmp_dir, os_env, lanternhall_env \\ []) do
    {peer, {:ok, _apps}} = start(tmp_dir, os_env, lanternhall_env)

    peer
  end

  defp start(tmp_dir, os_env, lanternhall_env \\ []) do
    app_env = Config.Reader.merge(app_env(tmp_dir), lanternhall: lanternhall_env)
    :ok = SQLite3.storage_up(app_env[:lanternhall][Lanternhall.Repo])

    peer =
      start_supervised!(%{
        id: :peer,
        start: {:peer, :start_link, [%{connection: :standard_io, env: os_env}]}
      })

    :ok = :peer.call(peer, :code, :add_paths, [:code.get_path()])
    :ok = :peer.call(peer, Application, :put_all_env, [app_env, [persistent: true]])
    :ok = :peer.call(peer, :logger, :set_primary_config, [:level, :warning])

    {peer, :peer.call(peer, Application, :ensure_all_started, [:lanternhall], @boot_timeout)}
  end

  defp app_env(tmp_dir) do
    compile_time = Config.Reader.read!(Path.join(@config_dir, "config.exs"), env: :test)
    runtime = Config.Reader.read!(Path.join(@config_dir, "runtime.exs"), env: :test)

    compile_time
    |> Config.Reader.merge(runtime)
    |> Config.Reader.merge(
      lanternhall: [
        {Lanternhall.Repo, database: Path.join(tmp_dir, "boot.db")},
        {LanternhallWeb.Endpoint, server: false}
      ]
    )
  end

  defp migrated?(peer) do
    :peer.call(peer, Ecto.Adapters.SQL, :table_exists?, [Lanternhall.Repo, "schema_migrations"])
  end

  defp table_count(tmp_dir) do
    {:ok, db} = Driver.open(Path.join(tmp_dir, "boot.db"))

    {:ok, statement} =
      Driver.prepare(db, "SELECT count(*) FROM sqlite_master WHERE type = 'table'")

    {:row, [count]} = Driver.step(db, statement)
    :ok = Driver.release(db, statement)
    :ok = Driver.close(db)

    count
  end
end
