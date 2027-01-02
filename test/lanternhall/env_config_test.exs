defmodule Lanternhall.EnvConfigTest do
  use ExUnit.Case, async: false

  alias Lanternhall.Platform.{Keys, Vault}

  @config_dir Path.expand("../../config", __DIR__)
  @repo_root Path.expand("../..", __DIR__)
  @personal_example Path.join(@config_dir, "install/personal.example.exs")

  @work_install Path.expand("../support/fixtures/install/work.exs", __DIR__)
  @prod_port 4321
  @prod_database "/nonexistent/lanternhall.db"
  @config_home Path.join(@repo_root, "tmp/env_config_test")

  @default_vars %{
    "LANTERNHALL_CONFIG" => @work_install,
    "DATABASE_PATH" => @prod_database,
    "XDG_CONFIG_HOME" => @config_home,
    "RELEASE_COMMAND" => "start"
  }

  setup_all do
    File.rm_rf!(@config_home)
    create_keys(@config_home)
  end

  for {env, port} <- [dev: 4000, test: 4002, prod: @prod_port] do
    describe "#{env} endpoint" do
      setup do
        {:ok, endpoint: endpoint(unquote(env))}
      end

      test "binds to loopback only", %{endpoint: endpoint} do
        assert endpoint[:http][:ip] == {127, 0, 0, 1}
      end

      test "listens on port #{port}", %{endpoint: endpoint} do
        assert endpoint[:http][:port] == unquote(port)
      end

      test "builds URLs for http://localhost:#{port}", %{endpoint: endpoint} do
        assert endpoint[:url][:scheme] in [nil, "http"]
        assert endpoint[:url][:host] == "localhost"
        assert endpoint[:url][:port] == unquote(port)
      end

      test "accepts LiveView sockets only from http://localhost:#{port}", %{endpoint: endpoint} do
        assert endpoint[:check_origin] == ["//localhost:#{unquote(port)}"]
      end
    end
  end

  test "the running test endpoint listens on 127.0.0.1:4002 only" do
    assert LanternhallWeb.Endpoint.server_info(:http) == {:ok, {{127, 0, 0, 1}, 4002}}
  end

  # Browsers send a host's cookies to every port on it, so envs sharing a cookie name on
  # one machine would overwrite each other's session and CSRF token.
  test "dev, test and prod each name their session cookie differently" do
    names = for env <- [:dev, :test, :prod], do: app_config(env)[:session_cookie]

    assert Enum.all?(names, &is_binary/1)
    assert names == Enum.uniq(names)
  end

  test "prod serves HTTP when PHX_SERVER is set" do
    assert endpoint(:prod, %{"PHX_SERVER" => "true"})[:server] == true
  end

  test "prod leaves `server` unset when PHX_SERVER is unset" do
    refute Keyword.has_key?(endpoint(:prod, %{"PHX_SERVER" => nil}), :server)
  end

  describe "database" do
    test "dev, test and prod each use their own file" do
      databases =
        for env <- [:dev, :test, :prod], do: {env, app_config(env)[Lanternhall.Repo][:database]}

      assert databases == [
               dev: Path.join(@repo_root, "lanternhall_dev.db"),
               test: Path.join(@repo_root, "lanternhall_test.db"),
               prod: @prod_database
             ]
    end

    for env <- [:dev, :prod] do
      test "#{env} opens its file with the settings of test" do
        assert database_settings(unquote(env)) == database_settings(:test)
      end
    end

    test "the running test repo uses lanternhall_test.db" do
      assert Lanternhall.Repo.config()[:database] == Path.join(@repo_root, "lanternhall_test.db")
    end

    test "prod stops when DATABASE_PATH is unset" do
      assert_raise RuntimeError, ~r/DATABASE_PATH is missing/, fn ->
        app_config(:prod, %{"DATABASE_PATH" => nil})
      end
    end
  end

  describe "the log" do
    for env <- [:dev, :prod] do
      test "#{env} hides the same parameters as test" do
        assert hidden_parameters(unquote(env)) == hidden_parameters(:test)
      end
    end
  end

  describe "keys" do
    test "prod takes them from the key files, and not from SECRET_KEY_BASE" do
      keys = Keys.load!(%{"XDG_CONFIG_HOME" => @config_home})
      config = app_config(:prod, %{"SECRET_KEY_BASE" => String.duplicate("env", 32)})

      assert config[LanternhallWeb.Endpoint][:secret_key_base] == keys.secret_key_base
      assert config[Vault] == [key: keys.vault]
    end

    for command <- [nil, "start", "start_iex", "daemon", "daemon_iex"] do
      @tag :tmp_dir
      test "prod stops without the key files when the release command is #{inspect(command)}",
           %{tmp_dir: tmp_dir} do
        vars = %{"XDG_CONFIG_HOME" => tmp_dir, "RELEASE_COMMAND" => unquote(command)}
        error = assert_raise RuntimeError, fn -> app_config(:prod, vars) end

        for file <- ["vault.key", "secret_key_base", "cookie"] do
          path = Path.join([tmp_dir, "lanternhall", "keys", file])
          assert Exception.message(error) =~ "lanternhall config: #{path} does not exist"
        end
      end
    end

    @tag :tmp_dir
    test "prod has no key at all under the release command eval, which creates the files",
         %{tmp_dir: tmp_dir} do
      config = app_config(:prod, %{"XDG_CONFIG_HOME" => tmp_dir, "RELEASE_COMMAND" => "eval"})

      refute Keyword.has_key?(config[LanternhallWeb.Endpoint], :secret_key_base)
      refute Keyword.has_key?(config, Vault)
    end

    for env <- [:dev, :test] do
      test "#{env} uses fixed keys that read as fake" do
        config = app_config(unquote(env))
        secret_key_base = config[LanternhallWeb.Endpoint][:secret_key_base]
        vault_key = config[Vault][:key]

        assert secret_key_base =~ ~r/^fake-#{unquote(env)}-/
        assert byte_size(secret_key_base) == 64
        assert vault_key =~ ~r/^fake-#{unquote(env)}-/
        assert byte_size(vault_key) == 32
      end
    end
  end

  describe "env-only code" do
    test "only test compiles the fixture features' routes" do
      assert flag_per_env(:fixture_routes) == [dev: false, test: true, prod: false]
    end

    test "only test holds Oban's jobs back and answers the client's calls with a stub" do
      assert for(env <- [:dev, :test, :prod], do: app_config(env)[Oban][:testing]) ==
               [nil, :manual, nil]

      assert flag_per_env(Lanternhall.Platform.HTTP) == [dev: false, test: true, prod: false]
    end

    test "only dev compiles the LiveDashboard route" do
      assert flag_per_env(:dev_routes) == [dev: true, test: false, prod: false]
    end

    for app <- [:phoenix_live_dashboard, :phoenix_live_reload] do
      test "#{app} is a dev-only dependency" do
        dep = List.keyfind(Mix.Project.config()[:deps], unquote(app), 0)

        assert {_app, _version, opts} = dep
        assert opts[:only] == :dev
      end
    end

    @dev_only_keys [:code_reloader, :debug_errors, :live_reload, :watchers]

    for env <- [:test, :prod], phx_server <- [nil, "true"] do
      test "the #{env} endpoint sets no dev-only key, PHX_SERVER #{inspect(phx_server)}" do
        endpoint = endpoint(unquote(env), %{"PHX_SERVER" => unquote(phx_server)})

        assert Keyword.take(endpoint, @dev_only_keys) == []
      end
    end

    test "the dev endpoint sets every dev-only key" do
      endpoint = endpoint(:dev)

      assert Enum.filter(@dev_only_keys, &endpoint[&1]) == @dev_only_keys
    end

    for env <- [:dev, :prod] do
      test "the #{env} registry holds no fixture features" do
        assert app_config(unquote(env))[:features] == [Lanternhall.Platform.PlatformFeature]
      end
    end
  end

  describe "install config" do
    for env <- [:dev, :test], {value, state} <- [{nil, "unset"}, {"", "empty"}] do
      test "#{env} defaults to the synthetic personal example when LANTERNHALL_CONFIG is #{state}" do
        config = app_config(unquote(env), %{"LANTERNHALL_CONFIG" => unquote(value)})

        assert config[:install].path == @personal_example
      end
    end

    @tag :tmp_dir
    test "prod without LANTERNHALL_CONFIG reads $XDG_CONFIG_HOME/lanternhall/config.exs",
         %{tmp_dir: tmp_dir} do
      path = Path.join([tmp_dir, "lanternhall", "config.exs"])
      create_keys(tmp_dir)
      File.cp!(@work_install, path)

      config = app_config(:prod, %{"LANTERNHALL_CONFIG" => nil, "XDG_CONFIG_HOME" => tmp_dir})

      assert %{path: ^path, kind: :work} = config[:install]
    end

    test "dev honours LANTERNHALL_CONFIG" do
      config = app_config(:dev, %{"LANTERNHALL_CONFIG" => @work_install})
      assert %{path: @work_install, kind: :work} = config[:install]
    end

    test "test takes the synthetic personal example even when LANTERNHALL_CONFIG names a file" do
      config = app_config(:test, %{"LANTERNHALL_CONFIG" => @work_install})
      assert config[:install].path == @personal_example
    end

    @tag :tmp_dir
    test "prod stops with the problem named when the file is bad", %{tmp_dir: tmp_dir} do
      bad = Path.join(tmp_dir, "bad.exs")
      File.write!(bad, "import Config\nconfig :lanternhall, :install, kind: :home\n")

      assert_raise RuntimeError, ~r/^lanternhall config: :kind must be :personal or :work/, fn ->
        app_config(:prod, %{"LANTERNHALL_CONFIG" => bad})
      end
    end
  end

  defp endpoint(env, vars \\ %{}), do: app_config(env, vars)[LanternhallWeb.Endpoint]

  defp create_keys(config_home) do
    _paths = Keys.create_missing!(%{"XDG_CONFIG_HOME" => config_home})
    :ok
  end

  defp flag_per_env(key) do
    for env <- [:dev, :test, :prod], do: {env, app_config(env)[key] not in [nil, false]}
  end

  defp database_settings(env) do
    app_config(env)[Lanternhall.Repo]
    |> Keyword.take([:journal_mode, :busy_timeout, :secure_delete])
    |> Enum.sort()
  end

  defp hidden_parameters(env), do: config(env)[:phoenix][:filter_parameters]

  defp app_config(env, vars \\ %{}), do: config(env, vars)[:lanternhall]

  defp config(env, vars \\ %{}) do
    with_env_vars(Map.merge(@default_vars, vars), fn ->
      compile_time = Config.Reader.read!(Path.join(@config_dir, "config.exs"), env: env)
      runtime = Config.Reader.read!(Path.join(@config_dir, "runtime.exs"), env: env)
      Config.Reader.merge(compile_time, runtime)
    end)
  end

  defp with_env_vars(vars, fun) do
    previous = Map.new(vars, fn {key, _} -> {key, System.get_env(key)} end)
    Enum.each(vars, &put_env/1)

    try do
      fun.()
    after
      Enum.each(previous, &put_env/1)
    end
  end

  defp put_env({key, nil}), do: System.delete_env(key)
  defp put_env({key, value}), do: System.put_env(key, value)
end
